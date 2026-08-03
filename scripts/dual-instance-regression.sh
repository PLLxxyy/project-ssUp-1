#!/usr/bin/env bash
# 双副本部署一键回归脚本（可重复执行）。
#
# 覆盖断言：
#   1. 前后端镜像构建成功；
#   2. 同机同时启动两个独立副本；
#   3. 两副本后端 /api/health/ready 直连均 200，且 checks.mongodb/redis 均 up；
#   4. 两副本经前端 /api 代理访问后端均 200（修复代理 500 的回归断言）；
#   5. 两副本容器名、卷名、网络名各自独立，数据互不干扰；
#   6. 跨副本 JWT 不互通（副本2 token 访问副本1 返回 401）；
#   7. seed 幂等契约：第二次执行新增 0 条。
#
# 用法：
#   ./scripts/dual-instance-regression.sh           # 运行回归（结束自动清理）
#   KEEP=1 ./scripts/dual-instance-regression.sh    # 运行后保留容器便于排查
#   ./scripts/dual-instance-regression.sh down      # 仅清理之前的回归实例
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

ENV1="deploy/instance1.env"
ENV2="deploy/instance2.env"
PROJ1="exam-system"
PROJ2="exam-system2"

C1_BACKEND=24002
C1_FRONTEND=24001
C2_BACKEND=25002
C2_FRONTEND=25001

PASS=0
FAIL=0

green() { printf '\033[32m%s\033[0m\n' "$*"; }
red()   { printf '\033[31m%s\033[0m\n' "$*"; }
info()  { printf '\033[36m%s\033[0m\n' "$*"; }

assert() {
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then
    green "  [PASS] $desc"
    PASS=$((PASS + 1))
  else
    red "  [FAIL] $desc"
    FAIL=$((FAIL + 1))
  fi
}

http_code() {
  curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$@"
}

wait_ready() {
  local port="$1"; local i
  for i in $(seq 1 60); do
    [ "$(http_code "http://localhost:${port}/api/health/ready")" = "200" ] && return 0
    sleep 2
  done
  return 1
}

wait_frontend() {
  local port="$1"; local i
  for i in $(seq 1 45); do
    [ "$(curl -sL -o /dev/null -w '%{http_code}' --max-time 5 "http://localhost:${port}/api/health/live")" = "200" ] && return 0
    sleep 2
  done
  return 1
}

cleanup() {
  info ">> 清理回归实例..."
  docker compose --env-file "$ENV1" -p "$PROJ1" down --remove-orphans >/dev/null 2>&1 || true
  docker compose --env-file "$ENV2" -p "$PROJ2" down --remove-orphans >/dev/null 2>&1 || true
}

if [[ "${1:-}" == "down" ]]; then
  cleanup
  green "已清理"
  exit 0
fi

trap 'if [[ "${KEEP:-0}" != "1" ]]; then cleanup; fi' EXIT

cleanup

info "==> 步骤1：构建前后端镜像"
docker compose --env-file "$ENV1" -p "$PROJ1" build
green "镜像构建完成"

info "==> 步骤2：启动两个副本"
docker compose --env-file "$ENV1" -p "$PROJ1" up -d --build
docker compose --env-file "$ENV2" -p "$PROJ2" up -d --build

info "==> 步骤3：等待两副本就绪"
assert "副本1 后端 /api/health/ready 直连 200" wait_ready "$C1_BACKEND"
assert "副本2 后端 /api/health/ready 直连 200" wait_ready "$C2_BACKEND"

ready_body() { curl -s --max-time 5 "http://localhost:$1/api/health/ready"; }
assert_contains() { echo "$2" | grep -q "$3"; }

B1=$(ready_body "$C1_BACKEND")
B2=$(ready_body "$C2_BACKEND")
assert "副本1 ready 中 mongodb=up"   assert_contains "$B1" '"mongodb":{"status":"up"'
assert "副本1 ready 中 redis=up"     assert_contains "$B1" '"redis":{"status":"up"'
assert "副本2 ready 中 mongodb=up"   assert_contains "$B2" '"mongodb":{"status":"up"'
assert "副本2 ready 中 redis=up"     assert_contains "$B2" '"redis":{"status":"up"'

exec_seed() {
  local env_file="$1"; local proj="$2"; local i out
  for i in $(seq 1 15); do
    if out=$(docker compose --env-file "$env_file" -p "$proj" exec -T backend node dist/seed.js 2>&1); then
      return 0
    fi
    sleep 2
  done
  echo "$out" | tail -5 >&2
  return 1
}

info "==> 步骤4：初始化两副本数据（幂等 seed）"
assert "副本1 seed 执行成功" exec_seed "$ENV1" "$PROJ1"
assert "副本2 seed 执行成功" exec_seed "$ENV2" "$PROJ2"
green "seed 完成"

info "==> 步骤5：前端 /api 代理链路断言（核心回归）"
assert "副本1 前端服务就绪" wait_frontend "$C1_FRONTEND"
assert "副本2 前端服务就绪" wait_frontend "$C2_FRONTEND"
assert "副本1 前端 /api/health/live 代理 200"  test "$(curl -sL -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:${C1_FRONTEND}/api/health/live)" = "200"
assert "副本1 前端 /api/health/ready 代理 200" test "$(curl -sL -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:${C1_FRONTEND}/api/health/ready)" = "200"
assert "副本2 前端 /api/health/live 代理 200"  test "$(curl -sL -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:${C2_FRONTEND}/api/health/live)" = "200"
assert "副本2 前端 /api/health/ready 代理 200" test "$(curl -sL -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:${C2_FRONTEND}/api/health/ready)" = "200"

info "==> 步骤6：经前端 /api 代理登录（POST 链路）"
L1=$(curl -sL -X POST "http://localhost:${C1_FRONTEND}/api/auth/login" -H 'Content-Type: application/json' -d '{"email":"teacher@example.com","password":"teacher123456"}')
L2=$(curl -sL -X POST "http://localhost:${C2_FRONTEND}/api/auth/login" -H 'Content-Type: application/json' -d '{"email":"teacher@example.com","password":"teacher123456"}')
assert "副本1 登录成功" assert_contains "$L1" '"success":true'
assert "副本2 登录成功" assert_contains "$L2" '"success":true'

TOKEN1=$(echo "$L1" | python3 -c "import sys,json;print(json.load(sys.stdin)['token'])" 2>/dev/null || echo "")
TOKEN2=$(echo "$L2" | python3 -c "import sys,json;print(json.load(sys.stdin)['token'])" 2>/dev/null || echo "")

info "==> 步骤7：数据卷/资源独立性"
assert "副本1 容器独立存在" docker inspect exam-system-backend >/dev/null
assert "副本2 容器独立存在" docker inspect exam-system-backend-2 >/dev/null
assert "副本1 网络独立"     docker network inspect exam-system-network >/dev/null
assert "副本2 网络独立"     docker network inspect exam-system-network-2 >/dev/null
assert "副本1 数据卷独立"   docker volume inspect exam-system-mongodb-data >/dev/null
assert "副本2 数据卷独立"   docker volume inspect exam-system-mongodb-data-2 >/dev/null

info "==> 步骤8：认证隔离（跨副本 token 应 401）"
assert "副本2 token 访问副本1 题目接口 = 401" \
  test "$(http_code "http://localhost:${C1_BACKEND}/api/questions" -H "Authorization: Bearer ${TOKEN2}")" = "401"
assert "副本1 token 访问副本2 题目接口 = 401" \
  test "$(http_code "http://localhost:${C2_BACKEND}/api/questions" -H "Authorization: Bearer ${TOKEN1}")" = "401"
assert "副本1 token 访问副本1 题目接口 = 200" \
  test "$(http_code "http://localhost:${C1_BACKEND}/api/questions" -H "Authorization: Bearer ${TOKEN1}")" = "200"

info "==> 步骤9：seed 幂等契约（第二次执行新增 0 条）"
SECOND_SEED=$(docker compose --env-file "$ENV1" -p "$PROJ1" exec -T backend node dist/seed.js 2>&1)
assert "第二次 seed 题目新增 0 条" assert_contains "$SECOND_SEED" "新增 0 条"
assert "第二次 seed 账号已存在跳过" assert_contains "$SECOND_SEED" "已存在"

echo
info "================ 回归结果 ================"
echo "通过: $PASS   失败: $FAIL"
if [[ "$FAIL" -ne 0 ]]; then
  red "回归存在失败项"
  exit 1
fi
green "全部回归通过"
