#!/usr/bin/env bash
# Evaluator demo, run from your machine against the first server: make demo
# Shows: both nodes answer, the same admin cookie works on both, an upload made through one
# node is served by the other, only 22/80/443 are open, the database port is closed.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IP="${1:-$(sed -n 's/.*ansible_host=\([^ ]*\).*/\1/p' "$ROOT/inventory/hosts.ini" | head -1)}"
[ -n "$IP" ] || { echo "No server IP in inventory/hosts.ini" >&2; exit 1; }
env_val() { grep -E "^$1=" "$ROOT/.env" | head -1 | cut -d= -f2- | tr -d "'\"\r "; }
USER_="$(env_val WP_ADMIN_USER)"; PASS="$(env_val WP_ADMIN_PASSWORD)"
BASE="https://$IP"
JAR="$(mktemp)"; trap 'rm -f "$JAR" "${IMG:-}"' EXIT
pass=0; failn=0
check() { if [ "$2" = "ok" ]; then echo "  PASS  $1"; pass=$((pass+1)); else echo "  FAIL  $1"; failn=$((failn+1)); fi; }

echo "1. Load balancing: 20 requests"
served="$(for _ in $(seq 20); do curl -ksI --max-time 10 "$BASE/" | tr -d '\r' | awk -F': ' 'tolower($1)=="x-served-by"{print $2}'; done | sort | uniq -c)"
echo "$served" | sed 's/^/     /'
[ "$(echo "$served" | grep -c .)" -ge 2 ] && check "both nodes answered" ok || check "both nodes answered" no

echo "2. Page shows its server"
page="$(curl -ks "$BASE/")"
echo "$page" | grep -o 'Served by <strong>[^<]*' | sed 's/<strong>//; s/^/     /' | head -1
echo "$page" | grep -q 'cdn.jsdelivr.net/npm/normalize.css' && check "CSS loaded from a CDN (jsDelivr)" ok || check "CSS loaded from a CDN (jsDelivr)" no

echo "3. Admin session: 10 requests, the load balancer picks the node each time"
curl -ks -c "$JAR" -b "$JAR" -o /dev/null -H 'Cookie: wordpress_test_cookie=WP%20Cookie%20check' \
  --data-urlencode "log=$USER_" --data-urlencode "pwd=$PASS" -d "wp-submit=Log+In&testcookie=1" "$BASE/wp-login.php"
codes=""; nodes=""
for _ in $(seq 10); do
  out="$(curl -ks -b "$JAR" -D - -o /dev/null -w 'CODE=%{http_code}' "$BASE/wp-admin/" | tr -d '\r')"
  codes="$codes $(echo "$out" | sed -n 's/.*CODE=//p')"
  nodes="$nodes $(echo "$out" | awk -F': ' 'tolower($1)=="x-served-by"{print $2}')"
done
echo "     codes:$codes"
echo "     nodes:$(echo "$nodes" | tr ' ' '\n' | sort | uniq -c | tr '\n' ' ')"
[ -z "$(echo "$codes" | tr ' ' '\n' | grep -v '^200$' | grep .)" ] && check "logged in on every request" ok || check "logged in on every request" no
[ "$(echo "$nodes" | tr ' ' '\n' | grep -c . | head -1)" -ge 1 ] && [ "$(echo "$nodes" | tr ' ' '\n' | sort -u | grep -c .)" -ge 2 ] && check "answered by both nodes" ok || check "answered by both nodes" no

echo "4. Upload once, read from each node"
IMG="$(mktemp --suffix=.png)"
printf 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==' | base64 -d >"$IMG"
nonce="$(curl -ks -b "$JAR" "$BASE/wp-admin/media-new.php" | grep -o '"_wpnonce":"[a-f0-9]*"' | head -1 | cut -d'"' -f4)"
resp="$(curl -ks -b "$JAR" -F "async-upload=@$IMG;filename=cloud1-demo.png" -F "name=cloud1-demo.png" -F "action=upload-attachment" -F "_wpnonce=$nonce" "$BASE/wp-admin/async-upload.php")"
url="$(echo "$resp" | grep -o '"url":"[^"]*"' | head -1 | cut -d'"' -f4 | sed 's#\\##g')"
if [ -n "$url" ]; then
  path="/${url#*://*/}"
  echo "     $path"
  for n in 1 2; do
    c="$(curl -ks -o /dev/null -w '%{http_code}' "$BASE/_node/web-$n$path")"
    [ "$c" = "200" ] && check "uploaded file served by web-$n" ok || check "uploaded file served by web-$n (HTTP $c)" no
  done
else
  echo "     $(echo "$resp" | cut -c1-150)"
  check "upload accepted" no
fi

echo "5. Ports from outside"
if command -v nc >/dev/null; then
  for p in 80 443; do nc -z -w3 "$IP" $p && check "port $p open" ok || check "port $p open" no; done
  for p in 3306 9000 8080; do nc -z -w3 "$IP" $p && check "port $p closed" no || check "port $p closed" ok; done
else
  echo "  (install nc to test ports)"
fi

echo; echo "passed $pass, failed $failn"
[ "$failn" -eq 0 ]
