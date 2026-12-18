#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"${ROOT}/scripts/link-config.sh"
# shellcheck source=inventory.sh
source "${ROOT}/scripts/inventory.sh"
# shellcheck source=ensure-ansible.sh
source "${ROOT}/scripts/ensure-ansible.sh"
cloud1_need_real_host
cloud1_ensure_collections

cd "${ROOT}"
"${ANSIBLE}" cloud1 -i inventory/hosts.ini -b -m script -a scripts/eval-check.sh
