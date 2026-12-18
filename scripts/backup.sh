#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"${ROOT}/scripts/link-config.sh"
# shellcheck source=inventory.sh
source "${ROOT}/scripts/inventory.sh"
cloud1_need_real_host
cloud1_read_ssh

CONFIG="${CLOUD1_CONFIG:-${HOME}/.config/cloud-1}"
mkdir -p "${CONFIG}/backups"
f="$(ssh "${CLOUD1_SSH_OPTS[@]}" "${CLOUD1_SSHUSER}@${CLOUD1_HOST}" /usr/local/sbin/cloud1-backup)"
scp "${CLOUD1_SCP_OPTS[@]}" "${CLOUD1_SSHUSER}@${CLOUD1_HOST}:${f}" "${CONFIG}/backups/"
echo "saved ${CONFIG}/backups/$(basename "${f}")"
