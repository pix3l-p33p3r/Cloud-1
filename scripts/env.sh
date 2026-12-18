#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${CLOUD1_CONFIG:-$HOME/.config/cloud-1}"
mkdir -p "$CONFIG"
"${ROOT}/scripts/link-config.sh"
ENV_FILE="$CONFIG/.env" "${ROOT}/scripts/gen-env.sh" "$@"
exec "${ROOT}/scripts/link-config.sh"
