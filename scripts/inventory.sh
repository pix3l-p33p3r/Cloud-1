#!/usr/bin/env bash
# 192.0.2.x is a placeholder, not a live host.

_cloud1_inv_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
_cloud1_inv="${_cloud1_inv_root}/inventory/hosts.ini"

cloud1_need_real_host() {
  if grep -qE '^[^#]*ansible_host=192\.0\.2\.' "${_cloud1_inv}"; then
    echo "Put your server IP in inventory/hosts.ini first (it still has the 192.0.2.x placeholders)." >&2
    echo "To test on this machine instead, run: make local" >&2
    exit 1
  fi
}

cloud1_read_ssh() {
  CLOUD1_HOST="$(sed -n 's/.*ansible_host=\([^ ]*\).*/\1/p' "${_cloud1_inv}" 2>/dev/null | head -1)"
  CLOUD1_SSHUSER="$(sed -n 's/.*ansible_user=\([^ ]*\).*/\1/p' "${_cloud1_inv}" 2>/dev/null | head -1)"
  CLOUD1_SSHUSER="${CLOUD1_SSHUSER:-root}"
  CLOUD1_KEYFILE="$(sed -n 's/.*ansible_ssh_private_key_file=\([^ ]*\).*/\1/p' "${_cloud1_inv}" 2>/dev/null | head -1)"
  if [ -z "${CLOUD1_HOST}" ]; then
    echo "No server IP in inventory/hosts.ini" >&2
    exit 1
  fi
  CLOUD1_SSH_OPTS=(-o StrictHostKeyChecking=accept-new)
  CLOUD1_SCP_OPTS=(-q -o StrictHostKeyChecking=accept-new)
  if [ -n "${CLOUD1_KEYFILE}" ]; then
    CLOUD1_SSH_OPTS+=(-i "${CLOUD1_KEYFILE}" -o IdentitiesOnly=yes)
    CLOUD1_SCP_OPTS+=(-i "${CLOUD1_KEYFILE}" -o IdentitiesOnly=yes)
  fi
}
