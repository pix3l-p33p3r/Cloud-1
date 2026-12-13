#!/usr/bin/env bash
# Print every login and URL of the deployment: table by default, JSON with --json.
# Also writes credentials.txt (mode 600) into ~/.config/cloud-1, outside the repository.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="$ROOT/.env"
INV="$ROOT/inventory/hosts.ini"
[ -f "$ENV_FILE" ] || { echo "No .env. Run: make env" >&2; exit 1; }

val() { grep -E "^$1=" "$ENV_FILE" | head -1 | cut -d= -f2- | sed -e "s/^['\"]//" -e "s/['\"]\$//" | tr -d '\r '; }
hosts() { sed -n 's/.*ansible_host=\([^ ]*\).*/\1/p' "$INV" 2>/dev/null; }

mode="${1:-table}"
if [ "$mode" = "--json" ]; then
  python3 - "$ENV_FILE" "$INV" <<'PY'
import json, re, sys
env = {}
for line in open(sys.argv[1]):
    m = re.match(r"([A-Z][A-Z0-9_]*)=(.*)", line.strip())
    if m:
        env[m.group(1)] = m.group(2).strip("'\"")
hosts = re.findall(r"ansible_host=(\S+)", open(sys.argv[2]).read()) if len(sys.argv) > 2 else []
out = {"servers": [{"ip": h, "site": f"https://{h}/", "wp_admin": f"https://{h}/wp-admin/",
                    "phpmyadmin": f"https://{h}/phpmyadmin/"} for h in hosts],
       "wordpress": {"admin": {"user": env["WP_ADMIN_USER"], "password": env["WP_ADMIN_PASSWORD"]},
                     "author": {"user": env["WP_USER"], "password": env["WP_USER_PASSWORD"]}},
       "database": {"name": env["MYSQL_DATABASE"], "user": env["MYSQL_USER"], "password": env["MYSQL_PASSWORD"],
                    "root_password": env["MYSQL_ROOT_PASSWORD"]},
       "phpmyadmin": {"user": env["MYSQL_USER"], "password": env["MYSQL_PASSWORD"]}}
print(json.dumps(out, indent=2))
PY
  exit 0
fi

render() {
  local ip
  for ip in $(hosts); do
    printf '\nServer %s\n' "$ip"
    printf '  site         https://%s/\n' "$ip"
    printf '  wp-admin     https://%s/wp-admin/\n' "$ip"
    printf '  phpMyAdmin   https://%s/phpmyadmin/\n' "$ip"
    printf '  each node    https://%s/_node/web-1/   https://%s/_node/web-2/\n' "$ip" "$ip"
  done
  printf '\n%-22s %-22s %s\n' "SERVICE" "USER" "PASSWORD"
  printf '%-22s %-22s %s\n' "---------------------" "---------------------" "--------------------------"
  printf '%-22s %-22s %s\n' "WordPress admin" "$(val WP_ADMIN_USER)" "$(val WP_ADMIN_PASSWORD)"
  printf '%-22s %-22s %s\n' "WordPress author" "$(val WP_USER)" "$(val WP_USER_PASSWORD)"
  printf '%-22s %-22s %s\n' "phpMyAdmin / MariaDB" "$(val MYSQL_USER)" "$(val MYSQL_PASSWORD)"
  printf '%-22s %-22s %s\n' "MariaDB root" "root" "$(val MYSQL_ROOT_PASSWORD)"
  printf '\nSSH: ssh root@<ip>   (key login, no password)\n'
}

render
umask 077
CONFIG="${CLOUD1_CONFIG:-$HOME/.config/cloud-1}"
mkdir -p "$CONFIG"
render >"$CONFIG/credentials.txt"
printf '\nSaved to %s/credentials.txt. JSON: make creds FORMAT=json\n' "$CONFIG"
