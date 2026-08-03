#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

usage() {
  cat <<'EOF'
用法:
  ./deploy/up.sh [实例env文件...]

示例:
  ./deploy/up.sh                      # 与 docker compose up -d 等价（原单副本，端口 24001-24004）
  ./deploy/up.sh deploy/instance1.env deploy/instance2.env   # 同时启动两个副本
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -eq 0 ]]; then
  echo ">> 启动默认单副本（等价于 docker compose up -d）"
  docker compose up -d --build
  exit 0
fi

for env_file in "$@"; do
  if [[ ! -f "$env_file" ]]; then
    echo "!! 环境变量文件不存在: $env_file" >&2
    exit 1
  fi
  project_name=$(grep -E '^COMPOSE_PROJECT_NAME=' "$env_file" | head -1 | cut -d= -f2-)
  instance_id=$(grep -E '^INSTANCE_ID=' "$env_file" | head -1 | cut -d= -f2-)
  label="${instance_id:-default}"
  echo ">> 启动副本 [${label}] project=${project_name} env=${env_file}"
  docker compose --env-file "$env_file" -p "$project_name" up -d --build
done

echo ">> 所有副本已启动"
