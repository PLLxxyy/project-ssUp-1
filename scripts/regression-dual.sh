#!/usr/bin/env bash
# 双副本部署回归脚本（一键、可重复执行）
#
# 覆盖断言：
#   1. 前后端镜像构建成功
#   2. 同机同时启动两个独立副本（容器/卷/网络/端口均隔离）
#   3. 两个副本后端 /api/health/ready 均返回 200
#   4. 两个副本经前端 /api 代理访问后端均返回 200（修复 500 回归）
#   5. 两个副本前端首页均返回 200
#   6. 各自数据卷独立（教师账号 _id 不同；跨副本 JWT 互不可用）
#   7. seed 幂等（第二次执行新增 0 条）
#
# 用法：
#   ./scripts/regression-dual.sh            # 运行回归
#   KEEP=1 ./scripts/regression-dual.sh     # 运行后保留实例（用于排查）
#   ./scripts/regression-dual.sh down       # 清理上次可能残留的回归实例
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# 回归专用端口段（与默认 24001-24004 错开，避免冲突）
R1_FRONTEND=26001
R1_BACKEND=26002
R1_MONGO=26003
R1_REDIS=26004
R2_FRONTEND=26101
R2_BACKEND=26102
R2_MONGO=26103
R2_REDIS=26104

PROJ1="exam-reg1"
PROJ2="exam-reg2"
ID1="reg1"
ID2="reg2"

TMP_DIR="$(mktemp -d)"
trap 'cleanup' EXIT

log()  { printf '\033[1;34m[regression]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m[PASS]\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31m[FAIL]\033[0m %s\n' "$*" >&2; exit 1; }

cleanup() {
  if [[ "${KEEP:-0}" == "1" ]]; then
    log "KEEP=1 保留实例：project=$PROJ1 / $PROJ2（手动清理见脚本头部 down 用法）"
    return
  fi
  log "清理回归实例..."
  docker compose -p "$PROJ1" --env-file "$TMP_DIR/r1.env" down -v --remove-orphans >/dev/null 2>&1 || true
  docker compose -p "$PROJ2" --env-file "$TMP_DIR/r2.env" down -v --remove-orphans >/dev/null 2>&1 || true
  rm -rf "$TMP_DIR"
}

if [[ "${1:-}" == "down" ]]; then
  KEEP=0
  # 用占位 env 让 compose 能解析（即使文件已删）
  mkdir -p "$TMP_DIR"
  cat > "$TMP_DIR/r1.env" <<EOF
INSTANCE_ID=$ID1
COMPOSE_PROJECT_NAME=$PROJ1
FRONTEND_PORT=$R1_FRONTEND
BACKEND_PORT=$R1_BACKEND
MONGODB_PORT=$R1_MONGO
REDIS_PORT=$R1_REDIS
EOF
  cat > "$TMP_DIR/r2.env" <<EOF
INSTANCE_ID=$ID2
COMPOSE_PROJECT_NAME=$PROJ2
FRONTEND_PORT=$R2_FRONTEND
BACKEND_PORT=$R2_BACKEND
MONGODB_PORT=$R2_MONGO
REDIS_PORT=$R2_REDIS
EOF
  cleanup
  log "已清理回归实例"
  exit 0
fi

cat > "$TMP_DIR/r1.env" <<EOF
INSTANCE_ID=$ID1
COMPOSE_PROJECT_NAME=$PROJ1
FRONTEND_PORT=$R1_FRONTEND
BACKEND_PORT=$R1_BACKEND
MONGODB_PORT=$R1_MONGO
REDIS_PORT=$R1_REDIS
MONGO_DATABASE=exam_regression_1
JWT_SECRET=regression-secret-1
EOF

cat > "$TMP_DIR/r2.env" <<EOF
INSTANCE_ID=$ID2
COMPOSE_PROJECT_NAME=$PROJ2
FRONTEND_PORT=$R2_FRONTEND
BACKEND_PORT=$R2_BACKEND
MONGODB_PORT=$R2_MONGO
REDIS_PORT=$R2_REDIS
MONGO_DATABASE=exam_regression_2
JWT_SECRET=regression-secret-2
EOF

C1=(docker compose -p "$PROJ1" --env-file "$TMP_DIR/r1.env")
C2=(docker compose -p "$PROJ2" --env-file "$TMP_DIR/r2.env")

log "检查端口占用..."
for p in "$R1_FRONTEND" "$R1_BACKEND" "$R2_FRONTEND" "$R2_BACKEND"; do
  if lsof -iTCP:"$p" -sTCP:LISTEN -n -P >/dev/null 2>&1; then
    fail "端口 $p 已被占用，请先释放或设置 KEEP=1 后排查"
  fi
done

log "构建前后端镜像（两副本共用）..."
"${C1[@]}" build

log "启动副本1 ($PROJ1, 端口 $R1_FRONTEND/$R1_BACKEND/$R1_MONGO/$R1_REDIS)..."
"${C1[@]}" up -d

log "启动副本2 ($PROJ2, 端口 $R2_FRONTEND/$R2_BACKEND/$R2_MONGO/$R2_REDIS)..."
"${C2[@]}" up -d

wait_ready() {
  local name="$1" url="$2" attempts=60 i code
  for ((i=1; i<=attempts; i++)); do
    code=$(curl -s -o /dev/null -w '%{http_code}' "$url" 2>/dev/null || true)
    if [[ "$code" == "200" ]]; then
      ok "$name 就绪: $url -> 200"
      return 0
    fi
    sleep 2
  done
  fail "$name 在 ${attempts} 次尝试后仍未就绪: $url (last=$code)"
}

log "等待两副本后端就绪（直连后端）..."
wait_ready "副本1 后端 ready" "http://localhost:$R1_BACKEND/api/health/ready"
wait_ready "副本2 后端 ready" "http://localhost:$R2_BACKEND/api/health/ready"

log "等待两副本前端就绪..."
wait_ready "副本1 前端"      "http://localhost:$R1_FRONTEND/"
wait_ready "副本2 前端"      "http://localhost:$R2_FRONTEND/"

# 断言 4：经前端 /api 代理访问后端健康检查（关键回归点）
assert_via_proxy() {
  local name="$1" port="$2" code body status
  code=$(curl -s -o "$TMP_DIR/resp.json" -w '%{http_code}' "http://localhost:$port/api/health/ready")
  body=$(cat "$TMP_DIR/resp.json")
  if [[ "$code" != "200" ]]; then
    echo "$body" >&2
    fail "$name 经前端 /api 代理访问后端返回 $code（期望 200）"
  fi
  status=$(node -e "const d=JSON.parse(require('fs').readFileSync('$TMP_DIR/resp.json','utf8'));process.stdout.write(d.status||'')")
  if [[ "$status" != "ready" ]]; then
    fail "$name 代理响应 status=$status（期望 ready）"
  fi
  ok "$name 经前端 /api 代理 -> 200 ready（代理链路正常）"
}
log "验证前端 /api 代理链路（回归 500 问题）..."
assert_via_proxy "副本1" "$R1_FRONTEND"
assert_via_proxy "副本2" "$R2_FRONTEND"

# 健康检查契约不变：live 恒 200，ready 含 checks.mongodb/redis
assert_health_contract() {
  local port="$1" name="$2"
  curl -s "http://localhost:$port/api/health/live"  -o "$TMP_DIR/live.json"
  curl -s "http://localhost:$port/api/health/ready" -o "$TMP_DIR/ready.json"
  node -e "
    const live=JSON.parse(require('fs').readFileSync('$TMP_DIR/live.json','utf8'));
    const ready=JSON.parse(require('fs').readFileSync('$TMP_DIR/ready.json','utf8'));
    if(live.status!=='alive') throw new Error('$name live.status='+live.status);
    if(ready.status!=='ready') throw new Error('$name ready.status='+ready.status);
    if(!ready.checks||!ready.checks.mongodb||!ready.checks.redis) throw new Error('$name 缺少 checks');
    if(ready.checks.mongodb.status!=='up'||ready.checks.redis.status!=='up') throw new Error('$name 依赖未 up');
  " || fail "$name 健康检查契约不符"
  ok "$name 健康检查契约（live=alive / ready=ready / 依赖 up）保持不变"
}
assert_health_contract "$R1_BACKEND" "副本1"
assert_health_contract "$R2_BACKEND" "副本2"

# 初始化数据（各副本独立 seed）
log "副本1 执行 seed..."
docker exec "exam-system-backend-$ID1" node dist/seed.js | tee "$TMP_DIR/seed1.log" >/dev/null
log "副本2 执行 seed..."
docker exec "exam-system-backend-$ID2" node dist/seed.js | tee "$TMP_DIR/seed2.log" >/dev/null

# 幂等断言：第二次 seed 新增 0 条
idempotent_check() {
  local name="$1" container="$2"
  docker exec "$container" node dist/seed.js > "$TMP_DIR/seed-second.log" 2>&1
  if ! grep -q '新增 0 条' "$TMP_DIR/seed-second.log"; then
    cat "$TMP_DIR/seed-second.log" >&2
    fail "$name 第二次 seed 未输出 '新增 0 条'，幂等契约被破坏"
  fi
  ok "$name seed 幂等：第二次执行新增 0 条"
}
idempotent_check "副本1" "exam-system-backend-$ID1"
idempotent_check "副本2" "exam-system-backend-$ID2"

# 数据卷独立断言：两副本教师账号 _id 不同 + 跨副本 JWT 401
log "验证数据卷独立与认证隔离..."
T1=$(curl -s -X POST "http://localhost:$R1_BACKEND/api/auth/login" \
  -H 'Content-Type: application/json' \
  -d '{"email":"teacher@example.com","password":"teacher123456"}' \
  | node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{const j=JSON.parse(s);process.stdout.write(j.token||'')})")
T2=$(curl -s -X POST "http://localhost:$R2_BACKEND/api/auth/login" \
  -H 'Content-Type: application/json' \
  -d '{"email":"teacher@example.com","password":"teacher123456"}' \
  | node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{const j=JSON.parse(s);process.stdout.write(j.token||'')})")
[[ -n "$T1" && -n "$T2" ]] || fail "登录失败，无法获取 token"

ID1_UID=$(node -e "const t='$T1'.split('.')[1];const p=JSON.parse(Buffer.from(t,'base64url').toString());process.stdout.write(p.id||'')")
ID2_UID=$(node -e "const t='$T2'.split('.')[1];const p=JSON.parse(Buffer.from(t,'base64url').toString());process.stdout.write(p.id||'')")
[[ -n "$ID1_UID" && -n "$ID2_UID" && "$ID1_UID" != "$ID2_UID" ]] \
  || fail "两副本教师 _id 相同或为空（$ID1_UID vs $ID2_UID），数据卷未隔离"
ok "两副本教师账号 _id 不同（$ID1_UID != $ID2_UID），数据卷各自独立"

CROSS=$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:$R1_BACKEND/api/questions" -H "Authorization: Bearer $T2")
[[ "$CROSS" == "401" ]] || fail "跨副本 token 应返回 401，实际 $CROSS"
ok "跨副本 JWT 互不可用（副本2 token 访问副本1 -> 401），认证隔离"

# 经前端代理也能登录（端到端）
PROXY_LOGIN=$(curl -s -o /dev/null -w '%{http_code}' -X POST "http://localhost:$R1_FRONTEND/api/auth/login" \
  -H 'Content-Type: application/json' \
  -d '{"email":"teacher@example.com","password":"teacher123456"}')
[[ "$PROXY_LOGIN" == "200" ]] || fail "经前端代理登录返回 $PROXY_LOGIN（期望 200）"
ok "经前端 /api 代理登录成功 -> 200（端到端链路通）"

echo
ok "全部回归断言通过：镜像构建、双副本启动、就绪 200、前端代理 200、数据卷独立、幂等契约不变"
echo
echo "  副本1 前端: http://localhost:$R1_FRONTEND  后端: http://localhost:$R1_BACKEND"
echo "  副本2 前端: http://localhost:$R2_FRONTEND  后端: http://localhost:$R2_BACKEND"
