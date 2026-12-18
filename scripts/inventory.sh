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

# True for a normal IPv4 address. False for empty, garbage, and the
# documentation ranges the playbook refuses (192.0.2.0/24, 198.51.100.0/24, 203.0.113.0/24).
cloud1_usable_ip() {
  local ip="$1" o1 o2 o3 o4 extra o n
  [ -n "${ip}" ] || return 1
  extra=""
  IFS=. read -r o1 o2 o3 o4 extra <<EOF
${ip}
EOF
  [ -z "${extra}" ] || return 1
  [ -n "${o1}" ] && [ -n "${o2}" ] && [ -n "${o3}" ] && [ -n "${o4}" ] || return 1
  for o in "${o1}" "${o2}" "${o3}" "${o4}"; do
    case "${o}" in
      ''|*[!0-9]*) return 1 ;;
    esac
    n=$((10#${o}))
    [ "${n}" -le 255 ] || return 1
  done
  if [ "${o1}" = 192 ] && [ "${o2}" = 0 ] && [ "${o3}" = 2 ]; then
    return 1
  fi
  if [ "${o1}" = 198 ] && [ "${o2}" = 51 ] && [ "${o3}" = 100 ]; then
    return 1
  fi
  if [ "${o1}" = 203 ] && [ "${o2}" = 0 ] && [ "${o3}" = 113 ]; then
    return 1
  fi
  return 0
}

# make deploy: if the inventory is still the fake 192.0.2.x address, ask for the real one.
cloud1_ask_host() {
  if ! grep -qE '^[^#]*ansible_host=192\.0\.2\.' "${_cloud1_inv}"; then
    return 0
  fi
  if [ ! -t 0 ]; then
    echo "Put your server IP in inventory/hosts.ini first (it still has the 192.0.2.x placeholders)." >&2
    echo "To test on this machine instead, run: make local" >&2
    exit 1
  fi
  local ip dest tmp
  while true; do
    read -r -p "Server IP: " ip
    if cloud1_usable_ip "${ip}"; then
      break
    fi
    echo "Paste the real IPv4 of your server." >&2
  done
  dest="$(readlink -f "${_cloud1_inv}")"
  tmp="$(mktemp)"
  awk -v ip="${ip}" '
    BEGIN { done = 0 }
    /^[[:space:]]*#/ { print; next }
    /ansible_host=192\.0\.2\./ {
      if (done) {
        print "# " $0
      } else {
        sub(/ansible_host=192\.0\.2\.[0-9]+/, "ansible_host=" ip)
        done = 1
        print
      }
      next
    }
    { print }
  ' "${dest}" > "${tmp}"
  mv "${tmp}" "${dest}"
  chmod 600 "${dest}"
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
