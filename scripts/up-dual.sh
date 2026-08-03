#!/usr/bin/env bash
# 同时启动两个独立副本（实例 1 与实例 2）。
#
# 实例 1：不设置 INSTANCE_ID，沿用原单副本命名与端口 24001-24004；
# 实例 2：INSTANCE_ID=2，端口 24101-24104，容器名/卷名/网络名均带 -2 后缀。
#
# 用法：
#   ./scripts/up-dual.sh          # 启动两个副本
#   ./scripts/up-dual.sh down     # 停止并移除两个副本（保留数据卷）
#   ./scripts/up-dual.sh logs     # 查看两个副本日志
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

ACTION="${1:-up}"

compose() {
  local env_file="$1"
  shift
  docker compose --env-file "$env_file" -p "$(grep -E '^INSTANCE_ID=' "$env_file" | cut -d= -f2 | sed 's/^$/default/')" "$@"
}

case "$ACTION" in
  up)
    echo ">> 启动实例 1（.env.instance1，端口 24001-24004）..."
    compose .env.instance1 up -d --build
    echo ">> 启动实例 2（.env.instance2，端口 24101-24104）..."
    compose .env.instance2 up -d --build
    echo ">> 两个副本已启动。"
    echo "   实例 1 前端: http://localhost:24001  后端健康检查: http://localhost:24002/api/health/ready"
    echo "   实例 2 前端: http://localhost:24101  后端健康检查: http://localhost:24102/api/health/ready"
    ;;
  down)
    echo ">> 停止实例 2..."
    compose .env.instance2 down || true
    echo ">> 停止实例 1..."
    compose .env.instance1 down || true
    echo ">> 已停止并移除两个副本容器（数据卷保留）。"
    ;;
  logs)
    compose .env.instance1 logs -f --tail=100 &
    PID1=$!
    compose .env.instance2 logs -f --tail=100 &
    PID2=$!
    trap 'kill $PID1 $PID2 2>/dev/null || true' INT TERM
    wait $PID1 $PID2 || true
    ;;
  *)
    echo "未知命令: $ACTION（可用: up | down | logs）" >&2
    exit 1
    ;;
esac
