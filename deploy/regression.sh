#!/usr/bin/env bash
#
# 双副本部署回归测试（可一键重复执行）。
#
# 完整跑通：
#   1) 构建前端与后端镜像；
#   2) 在同一主机同时启动两个独立副本（A / B）；
#   3) 两副本的就绪检查 /api/health/ready 均返回 HTTP 200；
#   4) 校验两副本的数据卷各自独立、互不干扰；
#   5) 无论成败都清理本次回归产生的容器 / 卷 / 网络。
#
# 用法：
#   ./deploy/regression.sh            # 完整回归（构建 + 启动 + 校验 + 清理）
#   KEEP_UP=1 ./deploy/regression.sh  # 校验通过后保留两副本运行（调试用）
#
# 任何一步失败脚本立即以非 0 退出，便于 CI 捕获。

# ---- 解释器守卫 ----------------------------------------------------------
# 本机默认交互 shell 可能是 zsh；若脚本被以 `zsh 脚本`、`sh 脚本` 等方式调用，
# shebang 会被绕过，非 bash 解释器的 set -u / 词法展开语义不同，可能在数据隔离
# 阶段触发 "unbound variable" 而中止。这里统一 re-exec 到 bash，确保脚本始终由
# 其编写目标解释器执行，消除跨 shell 歧义（这是上次未根治的真正原因）。
if [ -z "${BASH_VERSION:-}" ]; then
  exec bash "$0" "$@"
fi

set -euo pipefail

cd "$(dirname "$0")/.."

# 使用独立的回归 stack 前缀与端口，避免与常规单/双副本部署冲突。
PROJECT_A="exam-reg-a"
PROJECT_B="exam-reg-b"
NET_A="${PROJECT_A}-net"
NET_B="${PROJECT_B}-net"

# 副本 A 端口
A_FRONTEND=25001; A_BACKEND=25002; A_MONGODB=25003; A_REDIS=25004
# 副本 B 端口
B_FRONTEND=26001; B_BACKEND=26002; B_MONGODB=26003; B_REDIS=26004

compose_a() {
  STACK_NAME="$PROJECT_A" \
  FRONTEND_PORT="$A_FRONTEND" BACKEND_PORT="$A_BACKEND" \
  MONGODB_PORT="$A_MONGODB" REDIS_PORT="$A_REDIS" \
  docker compose -p "$PROJECT_A" "$@"
}

compose_b() {
  STACK_NAME="$PROJECT_B" \
  FRONTEND_PORT="$B_FRONTEND" BACKEND_PORT="$B_BACKEND" \
  MONGODB_PORT="$B_MONGODB" REDIS_PORT="$B_REDIS" \
  docker compose -p "$PROJECT_B" "$@"
}

cleanup() {
  echo ""
  echo "==> 清理回归资源"
  compose_a down -v --remove-orphans >/dev/null 2>&1 || true
  compose_b down -v --remove-orphans >/dev/null 2>&1 || true
  # 兜底清理命名卷 / 网络（自定义 name 不随 down -v 全部移除时）。
  for v in "${PROJECT_A}-mongodb-data" "${PROJECT_A}-redis-data" "${PROJECT_A}-backend-uploads" \
           "${PROJECT_B}-mongodb-data" "${PROJECT_B}-redis-data" "${PROJECT_B}-backend-uploads"; do
    docker volume rm "$v" >/dev/null 2>&1 || true
  done
  for n in "$NET_A" "$NET_B"; do
    docker network rm "$n" >/dev/null 2>&1 || true
  done
}

fail() {
  echo "❌ 回归失败：$1" >&2
  exit 1
}

# 轮询就绪检查，直至 200 或超时。
wait_ready() {
  local name="$1" port="$2" tries=60
  echo -n "==> 等待 $name (:$port) 就绪 "
  for ((i=1; i<=tries; i++)); do
    local code
    code="$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:${port}/api/health/ready" 2>/dev/null || echo 000)"
    if [ "$code" = "200" ]; then
      echo " ✓ (HTTP 200)"
      return 0
    fi
    echo -n "."
    sleep 2
  done
  echo " ✗"
  return 1
}

# 仅在非 KEEP_UP 时于退出时清理。
if [ "${KEEP_UP:-0}" != "1" ]; then
  trap cleanup EXIT
fi

echo "========================================"
echo " 双副本部署回归测试"
echo "========================================"

# 先清理可能残留的上一次回归资源，保证可重复执行。
cleanup

# ---------- 1) 构建镜像 ----------
echo ""
echo "==> [1/4] 构建前端与后端镜像"
compose_a build backend frontend || fail "副本 A 镜像构建失败（前端或后端）"
compose_b build backend frontend || fail "副本 B 镜像构建失败（前端或后端）"

# ---------- 2) 同机并行启动两副本 ----------
echo ""
echo "==> [2/4] 同机同时启动两个副本"
compose_a up -d || fail "副本 A 启动失败"
compose_b up -d || fail "副本 B 启动失败"

# ---------- 3) 两副本就绪检查均 200 ----------
echo ""
echo "==> [3/4] 就绪检查（两副本均需 HTTP 200）"
wait_ready "副本 A" "$A_BACKEND" || fail "副本 A 就绪检查未通过"
wait_ready "副本 B" "$B_BACKEND" || fail "副本 B 就绪检查未通过"

echo "    副本 A 就绪响应: $(curl -s http://localhost:${A_BACKEND}/api/health/ready)"
echo "    副本 B 就绪响应: $(curl -s http://localhost:${B_BACKEND}/api/health/ready)"

# ---------- 4) 数据卷各自独立 ----------
echo ""
echo "==> [4/4] 校验数据卷各自独立、互不干扰"

# 4a) 命名卷必须成对且互不相同
for v in "${PROJECT_A}-mongodb-data" "${PROJECT_A}-redis-data" \
         "${PROJECT_B}-mongodb-data" "${PROJECT_B}-redis-data"; do
  docker volume inspect "$v" >/dev/null 2>&1 || fail "缺少独立数据卷 $v"
done
echo "    ✓ 两副本各自拥有独立命名卷"

# 通过 mongosh 在指定容器内执行 --eval（不使用 bash 数组，兼容 macOS 自带 bash 3.2 + set -u）。
# 用法：mongo_eval <container> <eval-js>
mongo_eval() {
  docker exec "$1" mongosh \
    -u admin -p admin123 --authenticationDatabase admin exam_system --quiet \
    --eval "$2"
}

# 4b) 向 A 写标记，确认 B 看不到；再向 B 写不同标记，确认 A 不受影响
mongo_eval "${PROJECT_A}-mongodb" 'db.reg_probe.deleteMany({}); db.reg_probe.insertOne({who:"A"});' >/dev/null \
  || fail "写入副本 A 失败"
mongo_eval "${PROJECT_B}-mongodb" 'db.reg_probe.deleteMany({}); db.reg_probe.insertOne({who:"B"});' >/dev/null \
  || fail "写入副本 B 失败"

A_VAL="$(mongo_eval "${PROJECT_A}-mongodb" 'db.reg_probe.findOne().who' | tr -d '[:space:]')"
B_VAL="$(mongo_eval "${PROJECT_B}-mongodb" 'db.reg_probe.findOne().who' | tr -d '[:space:]')"
A_CNT="$(mongo_eval "${PROJECT_A}-mongodb" 'db.reg_probe.countDocuments({})' | tr -d '[:space:]')"

[ "$A_VAL" = "A" ] || fail "副本 A MongoDB 数据被污染（期望 A，实际 $A_VAL）"
[ "$B_VAL" = "B" ] || fail "副本 B MongoDB 数据被污染（期望 B，实际 $B_VAL）"
[ "$A_CNT" = "1" ] || fail "副本 A MongoDB 记录数异常（期望 1，实际 $A_CNT）"
echo "    ✓ MongoDB 数据独立：A=$A_VAL, B=$B_VAL（互不可见）"

# 4c) Redis 独立
docker exec "${PROJECT_A}-redis" redis-cli set reg_probe A_val >/dev/null || fail "写入副本 A Redis 失败"
docker exec "${PROJECT_B}-redis" redis-cli set reg_probe B_val >/dev/null || fail "写入副本 B Redis 失败"
RA="$(docker exec "${PROJECT_A}-redis" redis-cli get reg_probe | tr -d '[:space:]')"
[ "$RA" = "A_val" ] || fail "副本 A Redis 数据被副本 B 污染（期望 A_val，实际 $RA）"
echo "    ✓ Redis 数据独立：A 写入后不受 B 影响"

echo ""
echo "========================================"
echo " ✅ 双副本回归全部通过"
echo "    - 前后端镜像构建成功"
echo "    - 两副本同机并行运行"
echo "    - 两副本就绪检查均 HTTP 200"
echo "    - 数据卷各自独立、互不干扰"
echo "========================================"

if [ "${KEEP_UP:-0}" = "1" ]; then
  echo "（KEEP_UP=1，保留两副本运行；手动清理请执行本脚本的 cleanup 段或 docker compose -p $PROJECT_A/-p $PROJECT_B down -v）"
fi
