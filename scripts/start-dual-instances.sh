#!/usr/bin/env bash
# 一键启动两个相互独立的副本（不含数据隔离断言；如需完整回归请用 regression-dual-instance.sh）
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

INSTANCE_1="${INSTANCE_1:-exam1}"
INSTANCE_2="${INSTANCE_2:-exam2}"

FRONTEND_PORT_1="${FRONTEND_PORT_1:-21001}"
BACKEND_PORT_1="${BACKEND_PORT_1:-21002}"
MONGODB_PORT_1="${MONGODB_PORT_1:-21003}"
REDIS_PORT_1="${REDIS_PORT_1:-21004}"

FRONTEND_PORT_2="${FRONTEND_PORT_2:-22001}"
BACKEND_PORT_2="${BACKEND_PORT_2:-22002}"
MONGODB_PORT_2="${MONGODB_PORT_2:-22003}"
REDIS_PORT_2="${REDIS_PORT_2:-22004}"

cleanup_on_error() {
  echo "启动失败，回滚已创建的副本..." >&2
  docker compose -p "${INSTANCE_1}" down >/dev/null 2>&1 || true
  docker compose -p "${INSTANCE_2}" down >/dev/null 2>&1 || true
}
trap 'cleanup_on_error' ERR

echo "==> 构建镜像（两个副本共用同一镜像）"
docker compose build

echo "==> 启动副本 1: ${INSTANCE_1} (前端 ${FRONTEND_PORT_1} / 后端 ${BACKEND_PORT_1} / Mongo ${MONGODB_PORT_1} / Redis ${REDIS_PORT_1})"
FRONTEND_PORT="${FRONTEND_PORT_1}" \
BACKEND_PORT="${BACKEND_PORT_1}" \
MONGODB_PORT="${MONGODB_PORT_1}" \
REDIS_PORT="${REDIS_PORT_1}" \
CORS_ORIGIN="http://localhost:${FRONTEND_PORT_1}" \
  docker compose -p "${INSTANCE_1}" up -d

echo "==> 启动副本 2: ${INSTANCE_2} (前端 ${FRONTEND_PORT_2} / 后端 ${BACKEND_PORT_2} / Mongo ${MONGODB_PORT_2} / Redis ${REDIS_PORT_2})"
FRONTEND_PORT="${FRONTEND_PORT_2}" \
BACKEND_PORT="${BACKEND_PORT_2}" \
MONGODB_PORT="${MONGODB_PORT_2}" \
REDIS_PORT="${REDIS_PORT_2}" \
CORS_ORIGIN="http://localhost:${FRONTEND_PORT_2}" \
  docker compose -p "${INSTANCE_2}" up -d

wait_ready() {
  local name="$1" port="$2"
  echo "==> 等待 ${name} 后端就绪..."
  for i in $(seq 1 60); do
    if curl -fs "http://localhost:${port}/api/health/ready" >/dev/null 2>&1; then
      echo "    ${name} 后端已就绪"
      return 0
    fi
    sleep 2
  done
  echo "    ${name} 后端就绪超时" >&2
  docker compose -p "${name}" logs backend >&2
  return 1
}

wait_ready "${INSTANCE_1}" "${BACKEND_PORT_1}"
wait_ready "${INSTANCE_2}" "${BACKEND_PORT_2}"

echo "==> 初始化副本 1 数据（严格模式，失败即中止）"
docker compose -p "${INSTANCE_1}" exec -T backend npm run seed:prod
echo "==> 初始化副本 2 数据（严格模式，失败即中止）"
docker compose -p "${INSTANCE_2}" exec -T backend npm run seed:prod

trap - ERR

echo ""
echo "============================================================"
echo " 双副本启动完成"
echo "------------------------------------------------------------"
echo " 副本 1 [${INSTANCE_1}]:"
echo "   前端:  http://localhost:${FRONTEND_PORT_1}"
echo "   后端:  http://localhost:${BACKEND_PORT_1}/api/health/ready"
echo "   Mongo: localhost:${MONGODB_PORT_1}"
echo "   Redis: localhost:${REDIS_PORT_1}"
echo " 副本 2 [${INSTANCE_2}]:"
echo "   前端:  http://localhost:${FRONTEND_PORT_2}"
echo "   后端:  http://localhost:${BACKEND_PORT_2}/api/health/ready"
echo "   Mongo: localhost:${MONGODB_PORT_2}"
echo "   Redis: localhost:${REDIS_PORT_2}"
echo "============================================================"
