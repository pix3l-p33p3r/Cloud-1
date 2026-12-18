#!/usr/bin/env bash
# Print every login and URL of the deployment: table by default, JSON with --json.
# Also writes credentials.txt (mode 600) into ~/.config/cloud-1, outside the repository.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="$ROOT/.env"
INV="$ROOT/inventory/hosts.ini"
[ -f "$ENV_FILE" ] || { echo "No .env. Run: make deploy" >&2; exit 1; }

val() { grep -E "^$1=" "$ENV_FILE" | head -1 | cut -d= -f2- | sed -e "s/^['\"]//" -e "s/['\"]\$//" | tr -d '\r '; }
hosts() { sed -n 's/.*ansible_host=\([^ ]*\).*/\1/p' "$INV" 2>/dev/null; }

json_escape() {
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\r'/\\r}
  s=${s//$'\t'/\\t}
  printf '%s' "$s"
}

json_creds_shell() {
  local ip first=1
  printf '{\n  "servers": ['
  while IFS= read -r ip; do
    [ -n "${ip}" ] || continue
    if [ "${first}" -eq 1 ]; then
      first=0
    else
      printf ','
    fi
    printf '\n    {"ip": "%s", "site": "https://%s/", "wp_admin": "https://%s/wp-admin/", "phpmyadmin": "https://%s/phpmyadmin/"}' \
      "$(json_escape "${ip}")" "$(json_escape "${ip}")" "$(json_escape "${ip}")" "$(json_escape "${ip}")"
  done < <(hosts)
  if [ "${first}" -eq 1 ]; then
    printf '],\n'
  else
    printf '\n  ],\n'
  fi
  printf '  "wordpress": {\n'
  printf '    "admin": {"user": "%s", "password": "%s"},\n' \
    "$(json_escape "$(val WP_ADMIN_USER)")" "$(json_escape "$(val WP_ADMIN_PASSWORD)")"
  printf '    "author": {"user": "%s", "password": "%s"}\n' \
    "$(json_escape "$(val WP_USER)")" "$(json_escape "$(val WP_USER_PASSWORD)")"
  printf '  },\n'
  printf '  "database": {"name": "%s", "user": "%s", "password": "%s", "root_password": "%s"},\n' \
    "$(json_escape "$(val MYSQL_DATABASE)")" "$(json_escape "$(val MYSQL_USER)")" \
    "$(json_escape "$(val MYSQL_PASSWORD)")" "$(json_escape "$(val MYSQL_ROOT_PASSWORD)")"
  printf '  "phpmyadmin": {"user": "%s", "password": "%s"}\n' \
    "$(json_escape "$(val MYSQL_USER)")" "$(json_escape "$(val MYSQL_PASSWORD)")"
  printf '}\n'
}

json_creds_jq() {
  local servers='[]' ip
  while IFS= read -r ip; do
    [ -n "${ip}" ] || continue
    servers="$(jq -c --arg ip "${ip}" \
      '. + [{ip:$ip, site:("https://"+$ip+"/"), wp_admin:("https://"+$ip+"/wp-admin/"), phpmyadmin:("https://"+$ip+"/phpmyadmin/")}]' \
      <<<"${servers}")"
  done < <(hosts)
  jq -n \
    --argjson servers "${servers}" \
    --arg admin_user "$(val WP_ADMIN_USER)" \
    --arg admin_password "$(val WP_ADMIN_PASSWORD)" \
    --arg author_user "$(val WP_USER)" \
    --arg author_password "$(val WP_USER_PASSWORD)" \
    --arg db_name "$(val MYSQL_DATABASE)" \
    --arg db_user "$(val MYSQL_USER)" \
    --arg db_password "$(val MYSQL_PASSWORD)" \
    --arg root_password "$(val MYSQL_ROOT_PASSWORD)" \
    '{
      servers: $servers,
      wordpress: {
        admin: {user: $admin_user, password: $admin_password},
        author: {user: $author_user, password: $author_password}
      },
      database: {name: $db_name, user: $db_user, password: $db_password, root_password: $root_password},
      phpmyadmin: {user: $db_user, password: $db_password}
    }'
}

mode="${1:-table}"
if [ "$mode" = "--json" ]; then
  if command -v jq >/dev/null 2>&1; then
    json_creds_jq
  else
    json_creds_shell
  fi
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
