#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"${ROOT}/scripts/link-config.sh"
# shellcheck source=inventory.sh
source "${ROOT}/scripts/inventory.sh"
cloud1_need_real_host
cloud1_read_ssh

FILE="${1:-}"
if [ -z "${FILE}" ]; then
  echo "usage: make restore FILE=<a dump from make backup>" >&2
  exit 1
fi

remote="$(ssh "${CLOUD1_SSH_OPTS[@]}" "${CLOUD1_SSHUSER}@${CLOUD1_HOST}" 'install -d -m 700 /srv/cloud-1/backups && mktemp --suffix=.sql.gz /srv/cloud-1/backups/restore-XXXXXX')"
scp "${CLOUD1_SCP_OPTS[@]}" "${FILE}" "${CLOUD1_SSHUSER}@${CLOUD1_HOST}:${remote}"
ssh "${CLOUD1_SSH_OPTS[@]}" "${CLOUD1_SSHUSER}@${CLOUD1_HOST}" "/usr/local/sbin/cloud1-restore '${remote}' && rm -f '${remote}'"
