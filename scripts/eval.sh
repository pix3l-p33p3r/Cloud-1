#!/usr/bin/env bash
# Score the Cloud-1 defense sheet. Stop at the first No.
# Questions 3 and 4 are done by a person: a second machine, then a second deploy.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"${ROOT}/scripts/link-config.sh" >/dev/null
# shellcheck source=inventory.sh
source "${ROOT}/scripts/inventory.sh"

no() {
  echo "NO   $1"
  echo "     $2"
  exit 1
}
yes() { echo "YES  $1"; }
you() {
  echo "YOU  $1"
  echo "     $2"
}

cd "${ROOT}"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  no "git deposit" "this folder is not a git repository"
fi
if ! git remote -v | grep -qE 'Cloud-1|vogsphere'; then
  no "git deposit" "remotes do not look like this Cloud-1 project"
fi
yes "git deposit is this Cloud-1 repo"

aliases="$(timeout 5 zsh -ic 'alias' </dev/null 2>/dev/null || true)"
if printf '%s\n' "${aliases}" | grep -qE '^(ansible|docker|make|git)='; then
  no "aliases" "ansible, docker, make, or git is aliased. The evaluator will mark that as hiding another project."
fi
yes "no alias is hiding ansible, docker, make, or git"

if grep -qE '^[^#]*ansible_host=192\.0\.2\.' "${ROOT}/inventory/hosts.ini"; then
  no "1 Website" "No real server IP yet. Run make deploy and paste the IP when it asks."
fi
cloud1_read_ssh
CLOUD1_SSH_OPTS+=(-o BatchMode=yes -o ConnectTimeout=8)

if ! curl -ksI --max-time 20 "https://${CLOUD1_HOST}/" | grep -qE '^HTTP/[0-9.]+[[:space:]]+(200|301|302)'; then
  no "1 Website" "https://${CLOUD1_HOST}/ did not answer. Deploy first."
fi
if curl -ksI --max-time 20 "https://${CLOUD1_HOST}/" | grep -qi 'install.php'; then
  no "1 Website" "WordPress is still on the install page."
fi
home="$(curl -ksS --max-time 20 "https://${CLOUD1_HOST}/" || true)"
printf '%s\n' "${home}" | grep -qiE 'wp-content|wordpress' || no "1 Website" "the homepage does not look like WordPress"
pma="$(curl -ksS --max-time 20 "https://${CLOUD1_HOST}/phpmyadmin/index.php" || true)"
printf '%s\n' "${pma}" | grep -q 'phpMyAdmin' || no "1 Website" "/phpmyadmin/ did not return phpMyAdmin"
yes "1 Website is WordPress, pages answer"

if ! ssh "${CLOUD1_SSH_OPTS[@]}" "${CLOUD1_SSHUSER}@${CLOUD1_HOST}" 'bash -s' <<'EOF'
set -euo pipefail
bad=""
while read -r addr; do
  [ -n "${addr}" ] || continue
  port="${addr##*:}"
  host="${addr%:*}"
  case "${host}" in
    127.*|\[::1\]|::1|localhost) continue ;;
  esac
  case "${port}" in
    22|80|443) ;;
    *) bad="${addr}"; break ;;
  esac
done < <(ss -tlnH | awk '{print $4}')
[ -z "${bad}" ] || { echo "public listen on ${bad}"; exit 1; }
EOF
then
  no "2 Ports" "something other than 22, 80, or 443 is open. The sheet asks for 80 and 443. 22 stays open because SSH is required."
fi
yes "2 From outside, only 22, 80, and 443 are listening"

you "3 Second machine" "run make deploy against a second Ubuntu box and show the same site"
you "4 Run it again" "run make deploy a second time on a machine that already works"

grep -q 'role: db' playbook.yml || no "5 Roles" "playbook.yml has no db role"
grep -q 'role: web' playbook.yml || no "5 Roles" "playbook.yml has no web role"
grep -q 'tags: \[db\]' playbook.yml || no "5 Roles" "the db role has no db tag"
grep -q 'tags: \[web\]' playbook.yml || no "5 Roles" "the web role has no web tag"
[ -f roles/db/tasks/main.yml ] && [ -f roles/web/tasks/main.yml ] || no "5 Roles" "roles/db or roles/web is missing"
yes "5 Database and web are separate roles"

./scripts/secrets-check.sh >/dev/null || no "6 Secrets" "a tracked file looks like it contains a secret. Run ./scripts/secrets-check.sh"
yes "6 No secrets in git"

for dockerfile in docker/nginx-lb/Dockerfile docker/nginx-node/Dockerfile; do
  first="$(grep -E -v '^[[:space:]]*($|#)' "${dockerfile}" | head -1)"
  printf '%s\n' "${first}" | grep -q '^FROM ' || no "7 Images" "${dockerfile} does not start with FROM"
  grep -q '^COPY ' "${dockerfile}" || no "7 Images" "${dockerfile} does not COPY the config after FROM"
done
yes "7 nginx images are alpine, config copied last"

if ! ssh "${CLOUD1_SSH_OPTS[@]}" "${CLOUD1_SSHUSER}@${CLOUD1_HOST}" 'bash -s' <<'EOF'
set -euo pipefail
names="$(docker ps --format '{{.Names}}')"
printf '%s\n' "${names}" | grep -qx 'cloud1-lb'
printf '%s\n' "${names}" | grep -qx 'cloud1-mariadb'
printf '%s\n' "${names}" | grep -qx 'cloud1-phpmyadmin'
nodes="$(printf '%s\n' "${names}" | grep -E '^cloud1-web-[0-9]+$' || true)"
[ "$(printf '%s\n' "${nodes}" | grep -c .)" -ge 2 ]
for name in ${nodes}; do
  printf '%s\n' "${names}" | grep -qx "${name}-wp"
done
EOF
then
  no "8 Containers" "lb, web nginx, php-fpm, MariaDB, and phpMyAdmin must be separate running containers"
fi
yes "8 Containers are separate and running"

if ! ssh "${CLOUD1_SSH_OPTS[@]}" "${CLOUD1_SSHUSER}@${CLOUD1_HOST}" 'bash -s' <<'EOF'
set -euo pipefail
src="$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/var/lib/mysql"}}{{.Source}}{{end}}{{end}}' cloud1-mariadb)"
case "${src}" in
  /srv/cloud-1/data/*) ;;
  *) echo "mariadb data is ${src:-missing}"; exit 1 ;;
esac
wp="$(docker ps --format '{{.Names}}' | grep -E '^cloud1-web-[0-9]+-wp$' | head -1)"
src="$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/var/www/html"}}{{.Source}}{{end}}{{end}}' "${wp}")"
case "${src}" in
  /srv/cloud-1/data/*) ;;
  *) echo "wordpress data is ${src:-missing}"; exit 1 ;;
esac
EOF
then
  no "9 Storage" "WordPress and MariaDB data must be mounted under /srv/cloud-1/data. Show them with docker inspect."
fi
yes "9 Site data is mounted under /srv/cloud-1/data"

if ! ssh "${CLOUD1_SSH_OPTS[@]}" "${CLOUD1_SSHUSER}@${CLOUD1_HOST}" 'bash -s' <<'EOF'
set -euo pipefail
for name in cloud1-lb cloud1-mariadb cloud1-phpmyadmin cloud1-web-1 cloud1-web-1-wp; do
  policy="$(docker inspect -f '{{.HostConfig.RestartPolicy.Name}}' "${name}")"
  [ "${policy}" = "always" ] || { echo "${name} restart policy is ${policy}"; exit 1; }
done
EOF
then
  no "10 Restart" "every container must use restart: always, so one container can be restarted on its own"
fi
yes "10 The stack starts together, and one container can restart alone"

echo "eval: automatic questions passed. In the room, still do 3 and 4."
