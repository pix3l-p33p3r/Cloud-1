#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"${ROOT}/scripts/link-config.sh"
exec "${ROOT}/scripts/gen-env.sh" "$@"
