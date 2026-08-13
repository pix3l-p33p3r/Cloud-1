#!/usr/bin/env bash
# Run on the deployed target (subject v7.1 checks an evaluator will actually do).
# From the control node:
#   ssh root@YOUR_IP 'bash -s' < scripts/eval-check.sh
set -euo pipefail

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

ok() {
  echo "OK: $*"
}

need() {
  command -v "$1" >/dev/null 2>&1 || fail "missing command: $1"
}

need ss
need docker
need curl

if ss -tlnp | grep -q ':3306'; then
  fail "host is listening on :3306 — MariaDB must not be published (Docker bypasses UFW)"
fi
ok "no host listener on :3306"

for name in cloud1-nginx cloud1-wordpress cloud1-mariadb cloud1-phpmyadmin; do
  running="$(docker inspect -f '{{.State.Running}}' "${name}" 2>/dev/null || echo false)"
  [ "${running}" = "true" ] || fail "container ${name} is not running"
done
ok "four site containers are running"

wp_headers="$(curl -kI -sS --max-time 20 https://127.0.0.1/)" || fail "cannot HEAD https://127.0.0.1/"
echo "${wp_headers}" | grep -qiE 'install\.php' && fail "WordPress HTTPS still points at install.php"
echo "${wp_headers}" | grep -qE '^HTTP/[0-9.]+[[:space:]]+(200|301|302)' \
  || fail "WordPress HTTPS unexpected response"$'\n'"${wp_headers}"
ok "WordPress HTTPS is not the installer"

http_code() {
  curl -kI -sS --max-time 20 -o /dev/null -w '%{http_code}' "$1"
}

for url in https://127.0.0.1/phpmyadmin/ https://127.0.0.1/phpmyadmin/index.php; do
  code="$(http_code "${url}" || true)"
  [ "${code}" = "200" ] || fail "${url} returned ${code} (expected 200; need location ^~ /phpmyadmin/)"
  ok "${url} -> 200"
done

pma_body="$(curl -ksS --max-time 20 https://127.0.0.1/phpmyadmin/index.php)" \
  || fail "cannot GET /phpmyadmin/index.php"
echo "${pma_body}" | grep -q 'phpMyAdmin' \
  || fail "/phpmyadmin/index.php body is not phpMyAdmin (WordPress 404? need location ^~ /phpmyadmin/)"
ok "/phpmyadmin/index.php body is phpMyAdmin"

echo "eval-check passed"
