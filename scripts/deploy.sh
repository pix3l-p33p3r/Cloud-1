#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${CLOUD1_CONFIG:-$HOME/.config/cloud-1}"
"${ROOT}/scripts/link-config.sh"
if [ ! -f "$CONFIG/.env" ]; then
  echo "No passwords yet. Running make env (written outside git)."
  "${ROOT}/scripts/env.sh"
fi
# shellcheck source=inventory.sh
source "${ROOT}/scripts/inventory.sh"
# shellcheck source=ensure-ansible.sh
source "${ROOT}/scripts/ensure-ansible.sh"
cloud1_ask_host
cloud1_need_real_host
cloud1_ensure_collections

N="${1:-2}"
case "${N}" in
  *[!0-9]*|"")
    echo "N must be a whole number (make deploy N=4)" >&2
    exit 1
    ;;
esac

cd "${ROOT}"
"${ANSIBLE_PLAYBOOK}" -i inventory/hosts.ini playbook.yml -e "{\"cloud1_web_nodes\": ${N}}"
"${ROOT}/scripts/show-creds.sh"
