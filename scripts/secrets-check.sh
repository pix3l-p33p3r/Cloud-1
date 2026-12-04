#!/usr/bin/env bash
# Fail if git-tracked files look like they contain secrets.
# Gitignored files (hosts.ini, .env) are not scanned.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${ROOT}"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "secrets-check: not a git repository; skip" >&2
  exit 0
fi

fail() {
  echo "FAIL: $*" >&2
  FAILED=1
}

FAILED=0
mapfile -t TRACKED < <(git ls-files)

in_doc_net() {
  python3 - "$1" <<'PY'
import ipaddress, sys
ip = ipaddress.ip_address(sys.argv[1])
docs = [
    ipaddress.ip_network("192.0.2.0/24"),
    ipaddress.ip_network("198.51.100.0/24"),
    ipaddress.ip_network("203.0.113.0/24"),
]
sys.exit(0 if any(ip in net for net in docs) else 1)
PY
}

for path in "${TRACKED[@]}"; do
  base="$(basename "${path}")"
  if [ "${base}" = "vault.yml" ]; then
    fail "tracked ${path}: vault.yml must stay gitignored (encrypt locally, never commit)"
    continue
  fi
  if [ "${base}" = "hosts.ini" ] || [ "${base}" = "local.ini" ] || [ "${path}" = "inventory/hosts" ]; then
    fail "tracked ${path}: live inventory must stay gitignored (commit hosts.example.ini only)"
  fi
  if [ "${base}" = ".env" ] || { [[ "${base}" == .env.* ]] && [ "${base}" != ".env.example" ]; }; then
    fail "tracked ${path}: ${base} must stay gitignored (commit .env.example only)"
  fi
  if [[ "${base}" == *.pem ]] || [[ "${base}" == *.key ]]; then
    fail "tracked ${path}: key/certificate material must not be committed"
  fi
done

if git grep -I -nE -- '-----BEGIN ([A-Z0-9]+ )?PRIVATE KEY-----' -- . >/dev/null 2>&1; then
  git grep -I -nE -- '-----BEGIN ([A-Z0-9]+ )?PRIVATE KEY-----' -- . >&2 || true
  fail "tracked file contains a PEM/OpenSSH private key header"
fi

while IFS= read -r line; do
  [ -z "${line}" ] && continue
  file="${line%%:*}"
  rest="${line#*:}"
  ip="$(printf '%s\n' "${rest}" | grep -oE 'ansible_host=[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | head -n1)"
  ip="${ip#ansible_host=}"
  [ -z "${ip}" ] && continue
  if ! in_doc_net "${ip}"; then
    fail "tracked ${file} has ansible_host=${ip} (only RFC 5737 documentation IPs are allowed in git)"
  fi
done < <(git grep -I -nE -- 'ansible_host=[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' -- . || true)

if [ "${FAILED}" -ne 0 ]; then
  echo "secrets-check failed" >&2
  exit 1
fi

echo "secrets-check passed"
