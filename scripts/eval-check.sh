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

# Only 80 and 443 may be open to the outside (SSH is checked by the firewall role).
exposed="$(ss -tlnH | awk '{print $4}' | sed 's/.*://' | sort -un | grep -vE '^(22|80|443|53)$' || true)"
for port in ${exposed}; do
  case "${port}" in
    3306|9000|8080) fail "host listens on :${port}; Docker bypasses UFW" ;;
  esac
done
ok "no database or php-fpm port on the host"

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
