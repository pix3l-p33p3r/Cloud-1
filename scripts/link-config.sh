#!/usr/bin/env bash
# Keep the private files OUTSIDE the repository, in ~/.config/cloud-1, and link them in.
#
# Why: .env (passwords) and inventory/hosts.ini (server IP) are gitignored. A checkout in /goinfre
# is wiped at logout, and a fresh clone gets the placeholder example files again. The real files
# now live in a folder that survives, and every clone just links to them.
#
#   ~/.config/cloud-1/.env           passwords        <- .env in the repo is a symlink to it
#   ~/.config/cloud-1/hosts.ini      server IPs       <- inventory/hosts.ini is a symlink to it
#   ~/.config/cloud-1/credentials.txt, backups/       written by make creds / make backup
#
# Never overwrites an existing file. A real .env or hosts.ini found in the repo is copied there first.
# Set CLOUD1_CONFIG to use another folder.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${CLOUD1_CONFIG:-$HOME/.config/cloud-1}"
mkdir -p "$CONFIG/backups"
chmod 700 "$CONFIG"

link() { # link <repo file> <config file> <example file>
  local repo="$1" store="$2" example="$3"
  if [ -L "$repo" ] && [ -f "$store" ] && [ "$(readlink -f "$repo")" = "$(readlink -f "$store")" ]; then
    return 0
  fi
  if [ ! -e "$store" ]; then
    if [ -f "$repo" ] && [ ! -L "$repo" ]; then
      cp "$repo" "$store"                       # keep what the user already had
      echo "copied $repo to $store"
    else
      cp "$example" "$store"
      echo "created $store from $(basename "$example")"
    fi
  fi
  if [ -e "$repo" ] && [ ! -L "$repo" ]; then
    cp "$repo" "$repo.bak"                      # keep a real file that is in the way
    echo "kept the old $repo as $repo.bak"
  fi
  ln -sfn "$store" "$repo"
  chmod 600 "$store"
}

link "$ROOT/.env" "$CONFIG/.env" "$ROOT/.env.example"
link "$ROOT/inventory/hosts.ini" "$CONFIG/hosts.ini" "$ROOT/inventory/hosts.example.ini"
