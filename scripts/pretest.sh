#!/usr/bin/env bash
# Before make deploy. The correction sheet gives 0 for an empty deposit and
# -42 for cheating. This checks the parts of that page that can be judged
# from the git repo: the right deposit, no hidden aliases, no secret,
# no API key, and no real public IP.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${ROOT}"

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

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  no "deposit" "this folder is not a git repository. An empty or wrong deposit is a 0."
fi
if ! git remote -v | grep -qE 'Cloud-1|vogsphere'; then
  no "deposit" "this remote is not your Cloud-1 deposit. The sheet says the git repo must match the student and the project."
fi
if ! git ls-files --error-unmatch playbook.yml >/dev/null 2>&1; then
  no "deposit" "playbook.yml is not in git. An empty deposit is a 0."
fi
yes "deposit is your Cloud-1 git repo, and it is not empty"

aliases="$(timeout 5 zsh -ic 'alias' </dev/null 2>/dev/null || true)"
if printf '%s\n' "${aliases}" | grep -qE '^(ansible|docker|make|git)='; then
  no "aliases" "ansible, docker, make, or git is aliased. The sheet marks that as cheating."
fi
yes "no alias is hiding ansible, docker, make, or git"

./scripts/secrets-check.sh >/dev/null || no "secrets" "a password, key, or live inventory is committed. The sheet says to be ruthless about hard-coded secrets."

# A real public address in git identifies the server. Loopback, the
# VirtualBox range, and the documentation ranges (192.0.2, 198.51.100, 203.0.113) are allowed.
is_public_ip() {
  local ip="$1" o1 o2 o3 o4 extra o n
  extra=""
  IFS=. read -r o1 o2 o3 o4 extra <<EOF
${ip}
EOF
  [ -z "${extra}" ] || return 1
  [ -n "${o1}" ] && [ -n "${o2}" ] && [ -n "${o3}" ] && [ -n "${o4}" ] || return 1
  for o in "${o1}" "${o2}" "${o3}" "${o4}"; do
    case "${o}" in
      ''|*[!0-9]*) return 1 ;;
    esac
    n=$((10#${o}))
    [ "${n}" -le 255 ] || return 1
  done
  [ "${o1}" = 0 ] || [ "${o1}" = 127 ] || [ "${o1}" = 10 ] && return 1
  [ "${o1}" = 192 ] && [ "${o2}" = 168 ] && return 1
  [ "${o1}" = 192 ] && [ "${o2}" = 0 ] && [ "${o3}" = 2 ] && return 1
  [ "${o1}" = 198 ] && [ "${o2}" = 51 ] && [ "${o3}" = 100 ] && return 1
  [ "${o1}" = 203 ] && [ "${o2}" = 0 ] && [ "${o3}" = 113 ] && return 1
  if [ "${o1}" = 172 ]; then
    n=$((10#${o2}))
    [ "${n}" -ge 16 ] && [ "${n}" -le 31 ] && return 1
  fi
  [ "${o1}" = 169 ] && [ "${o2}" = 254 ] && return 1
  [ "${ip}" = "255.255.255.0" ] && return 1
  return 0
}

while IFS= read -r ip; do
  [ -n "${ip}" ] || continue
  if is_public_ip "${ip}"; then
    no "secrets" "tracked files contain the public IP ${ip}. Do not commit the server address."
  fi
done < <(git grep -I -h -oE -- '[0-9]{1,3}(\.[0-9]{1,3}){3}' -- . || true)

if git grep -I -nE -- 'AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{20,}' -- . >/dev/null 2>&1; then
  no "secrets" "tracked files contain an API key or token."
fi
yes "no hard-coded password, API key, or public IP in git"

you "root account" "On the cloud site, root must be your student email or login. Anything else is cheat and the grade is -42. This script cannot see that page."

echo "pretest passed. Next: make deploy"
