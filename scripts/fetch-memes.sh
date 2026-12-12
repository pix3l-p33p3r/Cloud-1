#!/usr/bin/env bash
# Re-download the README memes into ressource/memes/ (imgflip template images).
# The captioned images are already committed; run this only if they are missing. Needs curl + Pillow.
set -euo pipefail
cd "$(dirname "$0")/../ressource/memes/templates"
while IFS= read -r line; do
  name="${line%%:*}"; src="${line#*:}"
  case "$src" in http*) url="$src" ;; *) url="https://i.imgflip.com/$src.jpg" ;; esac
  [ -s "$name.jpg" ] && continue
  curl -fsSL --max-time 30 -A "Mozilla/5.0" -o "$name.jpg" "$url"
  file -b "$name.jpg" | grep -q -E 'JPEG|PNG' || { echo "bad download: $name" >&2; rm -f "$name.jpg"; exit 1; }
  echo "fetched $name"
done <<'LIST'
batman-slap:9ehk
distracted-boyfriend:1ur9b0
expanding-brain:1jwhww
futurama-fry:1bgw
ancient-aliens:26am
mocking-spongebob:1otk96
one-does-not-simply:1bij
roll-safe:1h7in3
change-my-mind:24y43o
thinking-other-women:https://i.imgflip.com/1tl71a.jpg
clown-makeup:https://i.imgflip.com/38el31.jpg
pawn-stars:https://i.imgflip.com/19vcz0.jpg
evil-kermit:https://i.imgflip.com/1e7ql7.jpg
hide-pain-harold:https://i.imgflip.com/gk5el.jpg
mother-drowning:https://i.imgflip.com/46hhvr.jpg
soldier-child:https://i.imgflip.com/2tzo2k.jpg
grim-reaper:https://i.imgflip.com/1qg8fp.jpg
bike-fall:https://i.imgflip.com/1b42wl.jpg
trophy:https://i.imgflip.com/1wz1x.jpg
waiting-skeleton:https://i.imgflip.com/2fm6x.jpg
absolute-cinema:https://i.imgflip.com/8d317n.png
flex-tape:https://i.imgflip.com/2reqtg.png
buff-doge-cheems:https://i.imgflip.com/43a45p.png
monkey-puppet:https://i.imgflip.com/2gnnjh.jpg
LIST
python3 ../../../scripts/make-memes.py >/dev/null && echo "captions written"
