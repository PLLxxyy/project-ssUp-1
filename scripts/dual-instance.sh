#!/usr/bin/env bash
# 双副本（多实例）部署管理脚本
#
# 用法：
#   ./scripts/dual-instance.sh start     # 同时启动两个独立副本
#   ./scripts/dual-instance.sh stop      # 停止并移除两个副本
#   ./scripts/dual-instance.sh restart   # 重启两个副本
#   ./scripts/dual-instance.sh status    # 查看两个副本容器状态与就绪检查
#   ./scripts/dual-instance.sh logs <id> # 查看某个副本日志（id=1 或 2）
#   ./scripts/dual-instance.sh seed <id> # 对某个副本执行幂等初始化
#
# 也可仅启动单个实例：
#   INSTANCE_ID=1 FRONTEND_PORT=25001 BACKEND_PORT=25002 MONGODB_PORT=25003 REDIS_PORT=25004 \
#     docker compose up -d
set -euo pipefail

cd "$(dirname "$0")/.."

COMPOSE="docker compose"

INSTANCES=(1 2)

declare -A FRONTEND_PORT=( [1]=25001 [2]=25101 )
declare -A BACKEND_PORT=(  [1]=25002 [2]=25102 )
declare -A MONGODB_PORT=(  [1]=25003 [2]=25103 )
declare -A REDIS_PORT=(    [1]=25004 [2]=25104 )

instance_env() {
  local id="$1"
  cat <<EOF
INSTANCE_ID=${id}
FRONTEND_PORT=${FRONTEND_PORT[$id]}
BACKEND_PORT=${BACKEND_PORT[$id]}
MONGODB_PORT=${MONGODB_PORT[$id]}
REDIS_PORT=${REDIS_PORT[$id]}
EOF
}

compose_with_env() {
  local id="$1"; shift
  (
    set -a
    while IFS='=' read -r key value; do
      [[ -z "$key" || "$key" == \#* ]] && continue
      export "$key=$value"
    done < <(instance_env "$id")
    set +a
    $COMPOSE "$@"
  )
}

wait_for_ready() {
  local id="$1"
  local url="http://localhost:${BACKEND_PORT[$id]}/api/health/ready"
  local max_attempts="${2:-60}"
  local i
  for ((i = 1; i <= max_attempts; i++)); do
    local code
    code=$(curl -s -o /dev/null -w "%{http_code}" "$url" 2>/dev/null || true)
    if [[ "$code" == "200" ]]; then
      echo "  实例 ${id} 就绪: ${url} -> 200"
      return 0
    fi
    sleep 2
  done
  echo "  实例 ${id} 在 ${max_attempts} 次尝试后仍未就绪: ${url}" >&2
  return 1
}

start_instance() {
  local id="$1"
  echo ">>> 启动实例 ${id} (端口 前端${FRONTEND_PORT[$id]} 后端${BACKEND_PORT[$id]} Mongo${MONGODB_PORT[$id]} Redis${REDIS_PORT[$id]})"
  compose_with_env "$id" up -d --build
}

start() {
  for id in "${INSTANCES[@]}"; do
    start_instance "$id"
  done
  echo ">>> 等待两个副本就绪..."
  local ok=0
  for id in "${INSTANCES[@]}"; do
    if ! wait_for_ready "$id"; then
      ok=1
    fi
  done
  if [[ "$ok" -ne 0 ]]; then
    echo "部分副本未就绪，请查看日志：./scripts/dual-instance.sh logs <id>" >&2
    exit 1
  fi
  echo ""
  echo "两个副本均已就绪："
  echo "  实例1 前端: http://localhost:${FRONTEND_PORT[1]}  后端: http://localhost:${BACKEND_PORT[1]}"
  echo "  实例2 前端: http://localhost:${FRONTEND_PORT[2]}  后端: http://localhost:${BACKEND_PORT[2]}"
}

stop() {
  for id in "${INSTANCES[@]}"; do
    echo ">>> 停止并移除实例 ${id}"
    compose_with_env "$id" down --remove-orphans || true
  done
}

status() {
  for id in "${INSTANCES[@]}"; do
    echo ">>> 实例 ${id} 容器状态："
    compose_with_env "$id" ps
    local code
    code=$(curl -s -o /dev/null -w "%{http_code}" "http://localhost:${BACKEND_PORT[$id]}/api/health/ready" 2>/dev/null || true)
    echo "    /api/health/ready -> ${code:-无响应}"
  done
}

logs() {
  local id="${1:-1}"
  compose_with_env "$id" logs -f --tail=200
}

seed() {
  local id="${1:-1}"
  compose_with_env "$id" exec backend npm run seed
}

case "${1:-}" in
  start)   start ;;
  stop)    stop ;;
  restart) stop; start ;;
  status)  status ;;
  logs)    logs "${2:-1}" ;;
  seed)    seed "${2:-1}" ;;
  *)
    echo "用法: $0 {start|stop|restart|status|logs|seed} [实例ID]" >&2
    exit 1
    ;;
esac
