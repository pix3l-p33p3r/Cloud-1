#!/usr/bin/env bash
# Create group_vars/all/vault.yml from the example with random passwords.
# Does not overwrite an existing vault.yml.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EXAMPLE="$ROOT/group_vars/all/vault.yml.example"
DEST="$ROOT/group_vars/all/vault.yml"

if [[ ! -f "$EXAMPLE" ]]; then
  echo "missing $EXAMPLE" >&2
  exit 1
fi

if [[ -f "$DEST" ]]; then
  echo "$DEST already exists; not overwriting." >&2
  exit 0
fi

python3 - "$EXAMPLE" "$DEST" <<'PY'
import secrets
import string
import sys

src, dest = sys.argv[1], sys.argv[2]
alphabet = string.ascii_letters + string.digits

def token(length=28):
    return "".join(secrets.choice(alphabet) for _ in range(length))

text = open(src, encoding="utf-8").read()
for placeholder in (
    "CHANGE_ME_MYSQL_ROOT",
    "CHANGE_ME_MYSQL_USER",
    "CHANGE_ME_WP_ADMIN",
    "CHANGE_ME_WP_AUTHOR",
):
    text = text.replace(placeholder, token())

with open(dest, "w", encoding="utf-8") as handle:
    handle.write(text)

print(f"Wrote {dest} with generated passwords.")
print("Encrypt with: ansible-vault encrypt group_vars/all/vault.yml")
PY
