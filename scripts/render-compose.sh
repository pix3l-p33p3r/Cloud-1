#!/usr/bin/env bash
# Render docker-compose.yml and the two nginx configs from the Jinja templates.
# The .j2 files are the only source. Default node count is 2.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=ensure-ansible.sh
source "${ROOT}/scripts/ensure-ansible.sh"
cloud1_ensure_ansible

NODES=2
CHECK=0
for arg in "$@"; do
  case "${arg}" in
    --check) CHECK=1 ;;
    *[!0-9]*|"")
      echo "usage: $0 [--check] [node-count]" >&2
      exit 2
      ;;
    *) NODES="${arg}" ;;
  esac
done

export ANSIBLE_BECOME=false
cd "${ROOT}"

stale=()
render() {
  local src="$1" dest="$2" extra="$3" tmp rel
  rel="${dest#"${ROOT}/"}"
  if [ "${CHECK}" -eq 1 ]; then
    tmp="$(mktemp)"
    ANSIBLE_BECOME=false "${ANSIBLE}" localhost -i 'localhost,' -c local \
      -e ansible_become=false -e "${extra}" \
      -m ansible.builtin.template \
      -a "src=${src} dest=${tmp}" >/dev/null
    if [ ! -f "${dest}" ] || ! cmp -s "${tmp}" "${dest}"; then
      stale+=("${rel}")
    fi
    rm -f "${tmp}"
  else
    mkdir -p "$(dirname "${dest}")"
    ANSIBLE_BECOME=false "${ANSIBLE}" localhost -i 'localhost,' -c local \
      -e ansible_become=false -e "${extra}" \
      -m ansible.builtin.template \
      -a "src=${src} dest=${dest}" >/dev/null
    echo "wrote ${rel} (${NODES} web nodes)"
  fi
}

render "${ROOT}/roles/stack/templates/docker-compose.yml.j2" \
  "${ROOT}/docker-compose.yml" \
  "{\"cloud1_web_nodes\": ${NODES}}"
render "${ROOT}/roles/web/templates/nginx-lb.conf.j2" \
  "${ROOT}/docker/nginx-lb/conf/default.conf" \
  "{\"cloud1_web_nodes\": ${NODES}, \"cloud1_public_host\": \"_\", \"cloud1_pma_path\": \"/phpmyadmin/\"}"
render "${ROOT}/roles/web/templates/nginx-node.conf.j2" \
  "${ROOT}/docker/nginx-node/conf/default.conf" \
  "{\"item\": 1, \"cloud1_server_ip\": \"\"}"

if [ "${CHECK}" -eq 1 ]; then
  if [ "${#stale[@]}" -gt 0 ]; then
    echo "out of date: $(IFS=', '; echo "${stale[*]}"). Run make compose" >&2
    exit 1
  fi
  echo "docker-compose.yml matches its template"
fi
