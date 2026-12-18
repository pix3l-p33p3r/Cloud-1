#!/usr/bin/env bash
# ansible-core stays on 2.16–2.18: 2.19+ refuses the server Python (Ubuntu 20.04 is 3.8).

_cloud1_ensure_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Use ansible-playbook already on PATH (nix develop / flake). Create .venv only when it is absent.
cloud1_ensure_ansible() {
  local root="${_cloud1_ensure_root}"
  if command -v ansible-playbook >/dev/null 2>&1; then
    ANSIBLE_PLAYBOOK="$(command -v ansible-playbook)"
    ANSIBLE="$(command -v ansible || true)"
    ANSIBLE_GALAXY="$(command -v ansible-galaxy || true)"
  else
    if [ ! -x "${root}/.venv/bin/ansible-playbook" ]; then
      python3 -m venv "${root}/.venv"
      "${root}/.venv/bin/pip" install 'ansible-core>=2.16,<2.19'
    fi
    ANSIBLE_PLAYBOOK="${root}/.venv/bin/ansible-playbook"
    ANSIBLE="${root}/.venv/bin/ansible"
    ANSIBLE_GALAXY="${root}/.venv/bin/ansible-galaxy"
  fi
  if [ -z "${ANSIBLE}" ] || [ -z "${ANSIBLE_GALAXY}" ]; then
    echo "ansible and ansible-galaxy must be installed next to ansible-playbook" >&2
    exit 1
  fi
}

cloud1_ensure_collections() {
  local root="${_cloud1_ensure_root}" marker req
  cloud1_ensure_ansible
  marker="${root}/collections/.installed"
  req="${root}/requirements.yml"
  if [ ! -f "$marker" ] || [ "$req" -nt "$marker" ]; then
    "$ANSIBLE_GALAXY" collection install -r "$req" -p "${root}/collections"
    touch "$marker"
  fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -euo pipefail
  cloud1_ensure_collections
fi
