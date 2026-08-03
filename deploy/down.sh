#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

usage() {
  cat <<'EOF'
用法:
  ./deploy/down.sh [实例env文件...] [--volumes]

示例:
  ./deploy/down.sh deploy/instance1.env deploy/instance2.env   # 停止两个副本（保留数据卷）
  ./deploy/down.sh deploy/instance1.env --volumes              # 停止副本1并删除数据卷
EOF
}

VOLUMES_FLAG=""
ENV_FILES=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --volumes|-v)
      VOLUMES_FLAG="--volumes"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      ENV_FILES+=("$1")
      shift
      ;;
  esac
done

if [[ ${#ENV_FILES[@]} -eq 0 ]]; then
  echo ">> 停止默认单副本"
  docker compose down $VOLUMES_FLAG
  exit 0
fi

for env_file in "${ENV_FILES[@]}"; do
  if [[ ! -f "$env_file" ]]; then
    echo "!! 环境变量文件不存在: $env_file" >&2
    exit 1
  fi
  project_name=$(grep -E '^COMPOSE_PROJECT_NAME=' "$env_file" | head -1 | cut -d= -f2-)
  instance_id=$(grep -E '^INSTANCE_ID=' "$env_file" | head -1 | cut -d= -f2-)
  label="${instance_id:-default}"
  echo ">> 停止副本 [${label}] project=${project_name}"
  docker compose --env-file "$env_file" -p "$project_name" down $VOLUMES_FLAG
done

echo ">> 所有副本已停止"
