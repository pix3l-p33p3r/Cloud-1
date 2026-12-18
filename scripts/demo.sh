#!/usr/bin/env bash
# Evaluator demo, from your machine, against the first server: make demo
# Balancing, CDN, one admin session on both nodes, one upload seen by both,
# and that 3306/9000/8080 are closed.
#
# TLS: the certificate is read over SSH. A self-signed cert is then the trust
# anchor (curl --cacert). A public cert is checked with the system CAs.
# The admin password is not sent with certificate checks disabled.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/link-config.sh"
# shellcheck source=inventory.sh
source "$ROOT/scripts/inventory.sh"
cloud1_need_real_host
IP="${1:-$(sed -n 's/.*ansible_host=\([^ ]*\).*/\1/p' "$ROOT/inventory/hosts.ini" | head -1)}"
SSHUSER="$(sed -n 's/.*ansible_user=\([^ ]*\).*/\1/p' "$ROOT/inventory/hosts.ini" | head -1)"
SSHUSER="${SSHUSER:-root}"
KEYFILE="$(sed -n 's/.*ansible_ssh_private_key_file=\([^ ]*\).*/\1/p' "$ROOT/inventory/hosts.ini" | head -1)"
[ -n "$IP" ] || { echo "No server IP in inventory/hosts.ini" >&2; exit 1; }
SSH_OPTS=(-o StrictHostKeyChecking=accept-new -o BatchMode=yes)
[ -n "$KEYFILE" ] && SSH_OPTS+=(-i "$KEYFILE" -o IdentitiesOnly=yes)

env_val() { grep -E "^$1=" "$ROOT/.env" | head -1 | cut -d= -f2- | tr -d "'\"\r "; }
USER_="$(env_val WP_ADMIN_USER)"; PASS="$(env_val WP_ADMIN_PASSWORD)"
BASE="https://$IP"
JAR="$(mktemp)"; CERT="$(mktemp)"
trap 'rm -f "$JAR" "$CERT" "${IMG:-}"' EXIT
pass=0; failn=0
check() { if [ "$2" = "ok" ]; then echo "  PASS  $1"; pass=$((pass+1)); else echo "  FAIL  $1"; failn=$((failn+1)); fi; }

src="/srv/cloud-1/data/certs/fullchain.pem"
if [ -r "$src" ]; then
  cp "$src" "$CERT"
else
  # $src is expanded locally on purpose: it is a fixed absolute path.
  # shellcheck disable=SC2029
  ssh "${SSH_OPTS[@]}" "${SSHUSER}@${IP}" cat "$src" >"$CERT"
fi
[ -s "$CERT" ] || { echo "could not read the TLS certificate over SSH" >&2; exit 1; }

# openssl prints "subject=..." and "issuer=...". Compare the names, not the labels.
subj="$(openssl x509 -in "$CERT" -noout -subject 2>/dev/null | cut -d= -f2- || true)"
iss="$(openssl x509 -in "$CERT" -noout -issuer 2>/dev/null | cut -d= -f2- || true)"
if [ -n "$subj" ] && [ "$subj" = "$iss" ]; then
  CURL=(curl -sS --max-time 20 --cacert "$CERT")
else
  CURL=(curl -sS --max-time 20)
fi

echo "1. Load balancing: 20 requests"
served="$(for _ in $(seq 20); do "${CURL[@]}" -I "$BASE/" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-served-by"{print $2}'; done | sort | uniq -c)"
while IFS= read -r line; do printf '     %s\n' "$line"; done <<< "$served"
if [ "$(printf '%s\n' "$served" | grep -c .)" -ge 2 ]; then check "both nodes answered" ok; else check "both nodes answered" no; fi

echo "2. Page shows its server"
page="$("${CURL[@]}" "$BASE/")"
echo "$page" | grep -o 'Served by <strong>[^<]*' | sed 's/<strong>//; s/^/     /' | head -1
if grep -q 'cdn.jsdelivr.net/npm/normalize.css' <<<"$page"; then check "CSS loaded from a CDN (jsDelivr)" ok; else check "CSS loaded from a CDN (jsDelivr)" no; fi

echo "3. Admin session: 10 requests, the load balancer picks the node each time"
"${CURL[@]}" -c "$JAR" -b "$JAR" -o /dev/null -H 'Cookie: wordpress_test_cookie=WP%20Cookie%20check' \
  --data-urlencode "log=$USER_" --data-urlencode "pwd=$PASS" -d "wp-submit=Log+In&testcookie=1" "$BASE/wp-login.php"
codes=""; nodes=""
for _ in $(seq 10); do
  out="$("${CURL[@]}" -b "$JAR" -D - -o /dev/null -w 'CODE=%{http_code}' "$BASE/wp-admin/" | tr -d '\r')"
  codes="$codes $(echo "$out" | sed -n 's/.*CODE=//p')"
  nodes="$nodes $(echo "$out" | awk -F': ' 'tolower($1)=="x-served-by"{print $2}')"
done
echo "     codes:$codes"
echo "     nodes:$(echo "$nodes" | tr ' ' '\n' | sort | uniq -c | tr '\n' ' ')"
if ! printf '%s\n' "$codes" | tr ' ' '\n' | grep -v '^200$' | grep -q .; then check "logged in on every request" ok; else check "logged in on every request" no; fi
if [ "$(printf '%s\n' "$nodes" | tr ' ' '\n' | grep -c .)" -ge 1 ] && [ "$(printf '%s\n' "$nodes" | tr ' ' '\n' | sort -u | grep -c .)" -ge 2 ]; then check "answered by both nodes" ok; else check "answered by both nodes" no; fi

echo "4. Upload once, read from each node"
IMG="$(mktemp --suffix=.png)"
printf 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==' | base64 -d >"$IMG"
nonce="$("${CURL[@]}" -b "$JAR" "$BASE/wp-admin/media-new.php" | grep -o '"_wpnonce":"[a-f0-9]*"' | head -1 | cut -d'"' -f4)"
resp="$("${CURL[@]}" -b "$JAR" -F "async-upload=@$IMG;filename=cloud1-demo.png" -F "name=cloud1-demo.png" -F "action=upload-attachment" -F "_wpnonce=$nonce" "$BASE/wp-admin/async-upload.php")"
url="$(echo "$resp" | grep -o '"url":"[^"]*"' | head -1 | cut -d'"' -f4 | sed 's#\\##g')"
if [ -n "$url" ]; then
  path="/${url#*://*/}"
  echo "     $path"
  for n in 1 2; do
    c="$("${CURL[@]}" -o /dev/null -w '%{http_code}' "$BASE/_node/web-$n$path")"
    if [ "$c" = "200" ]; then check "uploaded file served by web-$n" ok; else check "uploaded file served by web-$n (HTTP $c)" no; fi
  done
else
  echo "     $(echo "$resp" | cut -c1-150)"
  check "upload accepted" no
fi

echo "5. Ports from outside"
if command -v nc >/dev/null; then
  for p in 80 443; do if nc -z -w3 "$IP" "$p"; then check "port $p open" ok; else check "port $p open" no; fi; done
  for p in 3306 9000 8080; do if nc -z -w3 "$IP" "$p"; then check "port $p closed" no; else check "port $p closed" ok; fi; done
else
  echo "  (install nc to test ports)"
fi

echo; echo "passed $pass, failed $failn"
[ "$failn" -eq 0 ]
