#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

usage() {
  cat <<'EOF'
用法:
  ./deploy/status.sh [实例env文件...]

示例:
  ./deploy/status.sh deploy/instance1.env deploy/instance2.env
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -eq 0 ]]; then
  docker compose ps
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
  echo "===== 副本 [${label}] project=${project_name} ====="
  docker compose --env-file "$env_file" -p "$project_name" ps
done
