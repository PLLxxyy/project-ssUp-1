#!/usr/bin/env bash
#
# 同一主机并行启动两个独立副本（A 与 B）。
# 每个副本拥有独立的容器名/卷名/网络名（由 STACK_NAME 区分）与对外端口，
# 数据各自持久化、互不干扰。
#
# 用法：
#   ./deploy/dual-up.sh            # 构建并启动两个副本
#   ./deploy/dual-up.sh down       # 停止并移除两个副本（保留数据卷）
#   ./deploy/dual-up.sh down -v    # 停止并移除两个副本及其数据卷
#
set -euo pipefail

cd "$(dirname "$0")/.."

ENV_A="deploy/instance-a.env"
ENV_B="deploy/instance-b.env"

# 从 env 文件读取 STACK_NAME 作为 compose project 名，确保两副本完全隔离。
stack_name() {
  grep -E '^STACK_NAME=' "$1" | cut -d= -f2
}

PROJECT_A="$(stack_name "$ENV_A")"
PROJECT_B="$(stack_name "$ENV_B")"

ACTION="${1:-up}"

if [ "$ACTION" = "down" ]; then
  shift || true
  echo "==> 停止副本 A ($PROJECT_A)"
  docker compose --env-file "$ENV_A" -p "$PROJECT_A" down "$@"
  echo "==> 停止副本 B ($PROJECT_B)"
  docker compose --env-file "$ENV_B" -p "$PROJECT_B" down "$@"
  echo "==> 两副本已停止"
  exit 0
fi

echo "==> 启动副本 A ($PROJECT_A)"
docker compose --env-file "$ENV_A" -p "$PROJECT_A" up -d --build

echo "==> 启动副本 B ($PROJECT_B)"
docker compose --env-file "$ENV_B" -p "$PROJECT_B" up -d --build

echo ""
echo "==> 两副本已启动："
echo "    副本 A: 前端 http://localhost:$(grep -E '^FRONTEND_PORT=' "$ENV_A" | cut -d= -f2)  后端 http://localhost:$(grep -E '^BACKEND_PORT=' "$ENV_A" | cut -d= -f2)"
echo "    副本 B: 前端 http://localhost:$(grep -E '^FRONTEND_PORT=' "$ENV_B" | cut -d= -f2)  后端 http://localhost:$(grep -E '^BACKEND_PORT=' "$ENV_B" | cut -d= -f2)"
