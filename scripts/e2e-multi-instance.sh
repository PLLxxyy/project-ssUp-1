#!/usr/bin/env bash
#
# 双副本部署回归脚本
# 覆盖：前后端镜像构建 → 同机同时启动两个副本 → 两副本就绪检查均 200 → 数据卷各自独立互不干扰
# 使用独立的测试项目名与端口段（24001-24014），不影响正式部署，可重复一键执行。
#
# 用法: bash scripts/e2e-multi-instance.sh
# 可用环境变量覆盖: E2E_PROJECT_A / E2E_PROJECT_B / E2E_A_*_PORT / E2E_B_*_PORT

set -euo pipefail

# 兼容本机 docker CLI 不在 PATH 的情况（如 OrbStack）
if ! command -v docker >/dev/null 2>&1 && [ -x "$HOME/.orbstack/bin/docker" ]; then
  export PATH="$HOME/.orbstack/bin:$PATH"
fi
command -v docker >/dev/null 2>&1 || { echo "未找到 docker 命令，请先安装 Docker"; exit 1; }

cd "$(dirname "$0")/.."

PROJECT_A="${E2E_PROJECT_A:-exam-e2e-a}"
PROJECT_B="${E2E_PROJECT_B:-exam-e2e-b}"

A_FRONTEND_PORT="${E2E_A_FRONTEND_PORT:-24001}"
A_BACKEND_PORT="${E2E_A_BACKEND_PORT:-24002}"
A_MONGODB_PORT="${E2E_A_MONGODB_PORT:-24003}"
A_REDIS_PORT="${E2E_A_REDIS_PORT:-24004}"

B_FRONTEND_PORT="${E2E_B_FRONTEND_PORT:-24011}"
B_BACKEND_PORT="${E2E_B_BACKEND_PORT:-24012}"
B_MONGODB_PORT="${E2E_B_MONGODB_PORT:-24013}"
B_REDIS_PORT="${E2E_B_REDIS_PORT:-24014}"

MONGO_URI_IN_CONTAINER='mongodb://admin:admin123@localhost:27017/exam_system?authSource=admin'

log() { echo ""; echo "==> $*"; }
pass() { echo "  [PASS] $*"; }

dump_logs() {
  echo ""
  echo "===== 实例 $PROJECT_A 最近日志 ====="
  docker compose -p "$PROJECT_A" logs --tail=40 2>&1 || true
  echo ""
  echo "===== 实例 $PROJECT_B 最近日志 ====="
  docker compose -p "$PROJECT_B" logs --tail=40 2>&1 || true
}

fail() {
  echo ""
  echo "[FAIL] $*"
  dump_logs
  exit 1
}

cleanup() {
  echo ""
  echo "==> 清理测试副本（含数据卷）"
  docker compose -p "$PROJECT_A" down -v --remove-orphans >/dev/null 2>&1 || true
  docker compose -p "$PROJECT_B" down -v --remove-orphans >/dev/null 2>&1 || true
}

# 结束时自动清理；启动前先清理历史残留，保证可重复执行
trap cleanup EXIT
trap 'fail "命令执行失败（第 $LINENO 行）"' ERR

start_instance() { # 项目名 前端端口 后端端口 mongo端口 redis端口
  FRONTEND_PORT="$2" BACKEND_PORT="$3" MONGODB_PORT="$4" REDIS_PORT="$5" \
    docker compose -p "$1" up -d --build
}

wait_http_200() { # URL 描述（重定向跟随），最长等待 150 秒
  local url="$1" desc="$2" code=""
  for _ in $(seq 1 75); do
    code="$(curl -sL -o /dev/null -w '%{http_code}' --max-time 5 "$url" 2>/dev/null || true)"
    if [ "$code" = "200" ]; then
      pass "$desc -> HTTP 200"
      return 0
    fi
    sleep 2
  done
  fail "$desc 就绪超时（最后状态码: ${code:-无响应}）"
}

wait_ready_ok() { # 后端就绪 URL 描述：不仅 200，且依赖均为 up
  local url="$1" desc="$2" body=""
  for _ in $(seq 1 75); do
    body="$(curl -sL --max-time 5 "$url" 2>/dev/null || true)"
    if echo "$body" | grep -q '"status":"ok"'; then
      pass "$desc -> 200 且 mongodb/redis 均 up"
      return 0
    fi
    sleep 2
  done
  fail "$desc 就绪超时（最后响应: ${body:-无响应}）"
}

mongo_count() { # mongo容器名 集合名
  docker exec "$1" mongosh "$MONGO_URI_IN_CONTAINER" --quiet --eval "db.$2.countDocuments()"
}

assert_eq() { # 实际 期望 描述
  if [ "$1" != "$2" ]; then
    fail "$3（期望 $2，实际 $1）"
  fi
  pass "$3 = $2"
}

echo "========================================"
echo " 双副本部署回归"
echo " 实例A: $PROJECT_A (前端 $A_FRONTEND_PORT / 后端 $A_BACKEND_PORT / Mongo $A_MONGODB_PORT / Redis $A_REDIS_PORT)"
echo " 实例B: $PROJECT_B (前端 $B_FRONTEND_PORT / 后端 $B_BACKEND_PORT / Mongo $B_MONGODB_PORT / Redis $B_REDIS_PORT)"
echo "========================================"

log "0/5 清理历史测试残留"
cleanup
pass "环境干净，可重复执行"

log "1/5 构建前后端镜像并同时启动两个副本"
start_instance "$PROJECT_A" "$A_FRONTEND_PORT" "$A_BACKEND_PORT" "$A_MONGODB_PORT" "$A_REDIS_PORT" &
PID_A=$!
start_instance "$PROJECT_B" "$B_FRONTEND_PORT" "$B_BACKEND_PORT" "$B_MONGODB_PORT" "$B_REDIS_PORT" &
PID_B=$!
wait "$PID_A" || fail "实例 $PROJECT_A 镜像构建或启动失败"
wait "$PID_B" || fail "实例 $PROJECT_B 镜像构建或启动失败"
pass "两个副本 8 个容器已并行启动"

log "2/5 就绪检查（后端探针 + 前端页面 + 前端 /api 代理）"
wait_ready_ok "http://localhost:${A_BACKEND_PORT}/api/health/ready" "A 后端就绪($A_BACKEND_PORT)"
wait_ready_ok "http://localhost:${B_BACKEND_PORT}/api/health/ready" "B 后端就绪($B_BACKEND_PORT)"
wait_http_200 "http://localhost:${A_FRONTEND_PORT}/" "A 前端首页($A_FRONTEND_PORT)"
wait_http_200 "http://localhost:${B_FRONTEND_PORT}/" "B 前端首页($B_FRONTEND_PORT)"
wait_http_200 "http://localhost:${A_FRONTEND_PORT}/api/health/ready" "A 前端 /api 代理($A_FRONTEND_PORT)"
wait_http_200 "http://localhost:${B_FRONTEND_PORT}/api/health/ready" "B 前端 /api 代理($B_FRONTEND_PORT)"

log "3/5 数据卷各自独立"
docker volume ls --format '{{.Name}}' | grep -qx "${PROJECT_A}_mongodb_data" \
  && pass "A 独立数据卷 ${PROJECT_A}_mongodb_data 存在" \
  || fail "A 缺少独立数据卷 ${PROJECT_A}_mongodb_data"
docker volume ls --format '{{.Name}}' | grep -qx "${PROJECT_B}_mongodb_data" \
  && pass "B 独立数据卷 ${PROJECT_B}_mongodb_data 存在" \
  || fail "B 缺少独立数据卷 ${PROJECT_B}_mongodb_data"

log "4/5 数据隔离：仅初始化 A，B 必须为空"
docker exec "${PROJECT_A}-backend-1" node dist/seed.js >/dev/null || fail "A 初始化数据失败"
assert_eq "$(mongo_count "${PROJECT_A}-mongodb-1" users)" "2" "A users"
assert_eq "$(mongo_count "${PROJECT_A}-mongodb-1" questions)" "20" "A questions"
assert_eq "$(mongo_count "${PROJECT_A}-mongodb-1" exams)" "1" "A exams"
assert_eq "$(mongo_count "${PROJECT_B}-mongodb-1" users)" "0" "B users（未初始化）"
assert_eq "$(mongo_count "${PROJECT_B}-mongodb-1" questions)" "0" "B questions（未初始化）"

log "5/5 数据隔离：初始化并破坏 B，A 必须不受影响"
docker exec "${PROJECT_B}-backend-1" node dist/seed.js >/dev/null || fail "B 初始化数据失败"
assert_eq "$(mongo_count "${PROJECT_B}-mongodb-1" users)" "2" "B users"
docker exec "${PROJECT_B}-mongodb-1" mongosh "$MONGO_URI_IN_CONTAINER" --quiet \
  --eval 'db.questions.deleteMany({}); db.users.insertOne({name:"隔离探针",email:"probe-b@example.com",password:"x",role:"student"})' >/dev/null
assert_eq "$(mongo_count "${PROJECT_B}-mongodb-1" questions)" "0" "B questions（已删空）"
assert_eq "$(mongo_count "${PROJECT_B}-mongodb-1" users)" "3" "B users（已加探针用户）"
assert_eq "$(mongo_count "${PROJECT_A}-mongodb-1" questions)" "20" "A questions（不受影响）"
assert_eq "$(mongo_count "${PROJECT_A}-mongodb-1" users)" "2" "A users（不受影响）"

docker exec "${PROJECT_A}-redis-1" redis-cli set e2e_probe only-in-A >/dev/null
B_REDIS_VAL="$(docker exec "${PROJECT_B}-redis-1" redis-cli get e2e_probe)"
assert_eq "$B_REDIS_VAL" "" "Redis 键在 B 副本中不可见"
assert_eq "$(docker exec "${PROJECT_A}-redis-1" redis-cli get e2e_probe)" "only-in-A" "Redis 键在 A 副本中可读"

echo ""
echo "========================================"
echo " 双副本部署回归全部通过"
echo "========================================"
