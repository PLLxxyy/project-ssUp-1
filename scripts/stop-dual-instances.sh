#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

INSTANCE_1="${INSTANCE_1:-exam1}"
INSTANCE_2="${INSTANCE_2:-exam2}"

echo "==> 停止并移除副本 1: ${INSTANCE_1}（保留数据卷）"
docker compose -p "${INSTANCE_1}" down

echo "==> 停止并移除副本 2: ${INSTANCE_2}（保留数据卷）"
docker compose -p "${INSTANCE_2}" down

echo "==> 双副本已停止"
echo "    如需连同数据卷一并清除，请执行:"
echo "      docker compose -p ${INSTANCE_1} down -v"
echo "      docker compose -p ${INSTANCE_2} down -v"
