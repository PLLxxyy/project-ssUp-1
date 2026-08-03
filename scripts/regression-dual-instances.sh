#!/usr/bin/env bash
# 双副本部署一键回归脚本
#
# 固化以下回归步骤并可重复执行：
#   1. 构建前后端镜像
#   2. 同机同时启动两个独立副本（实例1: 24001-24004，实例2: 25001-25004）
#   3. 两副本后端就绪检查均为 200（/api/health/ready 真实探测 MongoDB/Redis）
#   4. 经前端 /api 代理访问后端健康检查均为 200（回归：曾返回 500）
#   5. 两副本分别 seed 幂等初始化，断言数据各自独立、互不干扰
#   6. 停止并清理两个副本（容器、网络；默认保留数据卷，--clean 清除卷）
#
# 用法：
#   ./scripts/regression-dual-instances.sh            # 运行回归（保留数据卷）
#   ./scripts/regression-dual-instances.sh --clean    # 运行回归并在结束后删除数据卷
#   KEEP=1 ./scripts/regression-dual-instances.sh     # 结束后保留容器运行以便人工检查
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

ENV1="deploy/instance1.env"
ENV2="deploy/instance2.env"
PROJECT1="exam-system"
PROJECT2="exam-system2"

FE1=24001; BE1=24002
FE2=25001; BE2=25002

CLEAN_VOLUMES=0
KEEP_RUNNING=0
for arg in "$@"; do
  case "$arg" in
    --clean) CLEAN_VOLUMES=1 ;;
    --keep) KEEP_RUNNING=1 ;;
    -h|--help)
      sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "未知参数: $arg" >&2; exit 1 ;;
  esac
done
[[ "${KEEP:-0}" == "1" ]] && KEEP_RUNNING=1

PASS=0
FAIL=0
pass() { echo "  ✅ $*"; PASS=$((PASS+1)); }
fail() { echo "  ❌ $*" >&2; FAIL=$((FAIL+1)); }

compose1() { docker compose --env-file "$ENV1" -p "$PROJECT1" "$@"; }
compose2() { docker compose --env-file "$ENV2" -p "$PROJECT2" "$@"; }

cleanup() {
  if [[ "$KEEP_RUNNING" == "1" ]]; then
    echo ">> KEEP=1，保留容器运行，跳过自动清理。"
    return
  fi
  echo ">> 清理两个副本..."
  local vflag=""
  [[ "$CLEAN_VOLUMES" == "1" ]] && vflag="--volumes"
  compose2 down $vflag --remove-orphans >/dev/null 2>&1 || true
  compose1 down $vflag --remove-orphans >/dev/null 2>&1 || true
}
trap cleanup EXIT

wait_ready() {
  local name="$1" url="$2" attempts="${3:-60}"
  for ((i=1; i<=attempts; i++)); do
    local code
    code=$(curl -s -o /dev/null -w "%{http_code}" "$url" 2>/dev/null || true)
    if [[ "$code" == "200" ]]; then
      return 0
    fi
    sleep 2
  done
  echo "等待就绪超时: $name $url" >&2
  return 1
}

assert_status() {
  local desc="$1" expected="$2" url="$3"
  local code
  code=$(curl -s -o /dev/null -w "%{http_code}" "$url" 2>/dev/null || true)
  if [[ "$code" == "$expected" ]]; then
    pass "$desc -> $code"
  else
    fail "${desc} -> 期望 ${expected}，实际 ${code} (${url})"
  fi
}

assert_proxy_body() {
  local name="$1" port="$2"
  local body
  body=$(curl -s "http://localhost:${port}/api/health/ready" 2>/dev/null || true)
  if echo "$body" | grep -q '"status":"ready"'; then
    if echo "$body" | grep -q '"mongodb":{"status":"up"' && echo "$body" | grep -q '"redis":{"status":"up"'; then
      pass "$name 前端 /api 代理返回 ready 且 MongoDB/Redis 均 up"
    else
      fail "$name 前端 /api 代理返回非 ready 或依赖未 up: $body"
    fi
  else
    fail "$name 前端 /api 代理未返回 ready: $body"
  fi
}

echo "========================================"
echo " 双副本部署回归"
echo "========================================"

echo ">> [1/6] 构建前后端镜像"
compose1 build
echo "  镜像构建完成"

echo ">> [2/6] 启动两个独立副本"
compose1 up -d
compose2 up -d

echo ">> [3/6] 等待两副本后端就绪..."
wait_ready "实例1 后端" "http://localhost:${BE1}/api/health/ready" && pass "实例1 后端就绪 200" || fail "实例1 后端未就绪"
wait_ready "实例2 后端" "http://localhost:${BE2}/api/health/ready" && pass "实例2 后端就绪 200" || fail "实例2 后端未就绪"

assert_status "实例1 live" 200 "http://localhost:${BE1}/api/health/live"
assert_status "实例2 live" 200 "http://localhost:${BE2}/api/health/live"

echo ">> [4/6] 经前端 /api 代理访问后端（回归 500 问题）..."
assert_status "实例1 前端首页" 200 "http://localhost:${FE1}/"
assert_status "实例2 前端首页" 200 "http://localhost:${FE2}/"
assert_status "实例1 前端 /api/health/live" 200 "http://localhost:${FE1}/api/health/live"
assert_status "实例2 前端 /api/health/live" 200 "http://localhost:${FE2}/api/health/live"
assert_status "实例1 前端 /api/health/ready" 200 "http://localhost:${FE1}/api/health/ready"
assert_status "实例2 前端 /api/health/ready" 200 "http://localhost:${FE2}/api/health/ready"
assert_proxy_body "实例1" "$FE1"
assert_proxy_body "实例2" "$FE2"

echo ">> [5/6] 数据卷独立性与幂等初始化..."
# 两副本各自幂等 seed
docker exec "exam-system-backend" node dist/seed.js >/tmp/seed1.log 2>&1
docker exec "exam-system-backend-2" node dist/seed.js >/tmp/seed2.log 2>&1

# 首次 seed 后再次执行，断言新增 0 条（幂等契约不变）
docker exec "exam-system-backend" node dist/seed.js >/tmp/seed1b.log 2>&1
docker exec "exam-system-backend-2" node dist/seed.js >/tmp/seed2b.log 2>&1
if grep -q "新增 0 条" /tmp/seed1b.log; then pass "实例1 二次 seed 幂等（新增 0 条）"; else fail "实例1 二次 seed 非幂等"; fi
if grep -q "新增 0 条" /tmp/seed2b.log; then pass "实例2 二次 seed 幂等（新增 0 条）"; else fail "实例2 二次 seed 非幂等"; fi

# 数据独立性：两副本教师账号 _id 必须不同（各自独立 MongoDB 卷）
login_id() {
  curl -s -X POST "http://localhost:${1}/api/auth/login" \
    -H 'Content-Type: application/json' \
    -d '{"email":"teacher@example.com","password":"teacher123456"}' \
    | python3 -c "import sys,json;print(json.load(sys.stdin)['user']['id'])" 2>/dev/null || true
}
ID1=$(login_id "$BE1")
ID2=$(login_id "$BE2")
if [[ -n "$ID1" && -n "$ID2" && "$ID1" != "$ID2" ]]; then
  pass "两副本教师 _id 不同，数据独立（$ID1 vs $ID2）"
else
  fail "两副本教师 _id 相同或为空，数据未隔离（$ID1 vs $ID2）"
fi

# 跨副本 JWT 隔离：用实例2 的 token 访问实例1 应 401（不同 JWT_SECRET）
TOKEN2=$(curl -s -X POST "http://localhost:${BE2}/api/auth/login" -H 'Content-Type: application/json' \
  -d '{"email":"teacher@example.com","password":"teacher123456"}' | python3 -c "import sys,json;print(json.load(sys.stdin)['token'])" 2>/dev/null || true)
CROSS_CODE=$(curl -s -o /dev/null -w "%{http_code}" "http://localhost:${BE1}/api/questions" -H "Authorization: Bearer $TOKEN2" || true)
if [[ "$CROSS_CODE" == "401" ]]; then
  pass "跨副本 token 被拒绝（401），认证隔离"
else
  fail "跨副本 token 未被拒绝（实际 $CROSS_CODE），认证未隔离"
fi

echo ">> [6/6] 回归断言完成"
echo "========================================"
echo "  通过: $PASS   失败: $FAIL"
echo "========================================"

if [[ "$FAIL" -ne 0 ]]; then
  echo "回归失败，保留容器以便排查（不会自动清理）。" >&2
  trap - EXIT
  KEEP_RUNNING=1
  exit 1
fi

echo "回归全部通过。"
