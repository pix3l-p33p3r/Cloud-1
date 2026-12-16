#!/usr/bin/env bash
# Run on the deployed server. From your machine:  make check
# (or: ssh root@IP 'bash -s' < scripts/eval-check.sh)
set -euo pipefail

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "OK: $*"; }
need() { command -v "$1" >/dev/null 2>&1 || fail "missing command: $1"; }

need ss
need docker
need curl

# Web nodes in the running stack (cloud1-web-1, cloud1-web-2, ...).
nodes="$(docker ps --format '{{.Names}}' | grep -E '^cloud1-web-[0-9]+$' | sort -V || true)"
[ "$(echo "${nodes}" | grep -c .)" -ge 2 ] || fail "fewer than two web nodes are running"
ok "web nodes running: $(echo "${nodes}" | tr '\n' ' ')"

for name in cloud1-lb cloud1-mariadb cloud1-phpmyadmin ${nodes}; do
  running="$(docker inspect -f '{{.State.Running}}' "${name}" 2>/dev/null || echo false)"
  [ "${running}" = "true" ] || fail "container ${name} is not running"
done
ok "load balancer, database and phpMyAdmin are running"

# MariaDB and WordPress data must be bind-mounted under /srv/cloud-1/data.
mount_source() {
  local name="$1" dest="$2"
  docker inspect -f "$(printf '{{range .Mounts}}{{if eq .Destination "%s"}}{{.Source}}{{end}}{{end}}' "${dest}")" "${name}" 2>/dev/null || true
}
require_data_mount() {
  local name="$1" dest="$2" src
  src="$(mount_source "${name}" "${dest}")"
  case "${src}" in
    /srv/cloud-1/data/*) ;;
    *) fail "${name} ${dest} is not mounted under /srv/cloud-1/data (source: ${src:-none})" ;;
  esac
}
require_data_mount cloud1-mariadb /var/lib/mysql
wp_containers="$(docker ps --format '{{.Names}}' | grep -E '^cloud1-web-[0-9]+-wp$' || true)"
[ -n "${wp_containers}" ] || fail "no WordPress container is running"
for name in ${wp_containers}; do
  require_data_mount "${name}" /var/www/html
done
ok "MariaDB and WordPress data are mounted under /srv/cloud-1/data"

# From the internet, only 22, 80 and 443. Loopback listeners (resolved, local agents) do not count.
while read -r addr; do
  [ -n "${addr}" ] || continue
  port="${addr##*:}"
  host="${addr%:*}"
  case "${host}" in
    127.*|\[::1\]|::1|localhost) continue ;;
  esac
  case "${port}" in
    22|80|443) ;;
    *) fail "public listen on ${addr} (only 22, 80 and 443 may be open)" ;;
  esac
done < <(ss -tlnH | awk '{print $4}')
ok "public listeners are only 22, 80 and 443"

# The load balancer must really spread the requests.
seen="$(for _ in $(seq 1 20); do curl -ksI --max-time 10 https://127.0.0.1/ | tr -d '\r' | awk -F': ' 'tolower($1)=="x-served-by"{print $2}'; done | sort -u)"
[ "$(echo "${seen}" | grep -c .)" -ge 2 ] || fail "20 requests were all served by: ${seen:-nobody}"
ok "requests reach: $(echo "${seen}" | tr '\n' ' ')"

headers="$(curl -kI -sS --max-time 20 https://127.0.0.1/)" || fail "cannot HEAD https://127.0.0.1/"
echo "${headers}" | grep -qiE 'install\.php' && fail "WordPress still points at install.php"
echo "${headers}" | grep -qE '^HTTP/[0-9.]+[[:space:]]+(200|301|302)' || fail "unexpected response: ${headers}"
ok "WordPress answers over HTTPS"

code="$(curl -ksI --max-time 20 -o /dev/null -w '%{http_code}' https://127.0.0.1/phpmyadmin/index.php || true)"
[ "${code}" = "200" ] || fail "/phpmyadmin/index.php returned ${code}"
pma_body="$(curl -ksS --max-time 20 https://127.0.0.1/phpmyadmin/index.php)"
grep -q phpMyAdmin <<<"${pma_body}" || fail "phpMyAdmin page is not phpMyAdmin"
ok "phpMyAdmin answers"

echo "eval-check passed"
