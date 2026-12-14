#!/usr/bin/env python3
"""Write the captions INTO the meme images used by README.md.

Input : ressource/memes/templates/<name>.jpg   blank templates (scripts/fetch-memes.sh downloads them)
Output: ressource/memes/<name>.jpg             captioned images the README links to

Edit CAPTIONS, run `python3 scripts/make-memes.py`, commit the output images.
Each caption is (text, (x0, y0, x1, y1), style) with the box as fractions of the image.
Styles: "classic" = white text with black outline, "ink" = plain black text (for white areas).
Needs Pillow.
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "ressource/memes/templates"
OUT = ROOT / "ressource/memes"
FONT = "/usr/share/fonts/truetype/liberation2/LiberationSans-Bold.ttf"
WIDTH = 560

TOP = (0.03, 0.01, 0.97, 0.22)
BOTTOM = (0.03, 0.78, 0.97, 0.99)

# Small or busy templates get a white bar above and/or below the image: (top text, bottom text).
BARS = {
    "thinking-other-women": ("HER: I bet he's thinking about other women",
                             "HIM: web-2. Someone to finally take half the load off web-1."),
    "grim-reaper": ("THE $47 BILL FOR THE SERVER YOU FORGOT TO DELETE", "knocking on your door, dipshit"),
}

CAPTIONS = {
    "thinking-other-women": [],
    "grim-reaper": [],
    "clown-makeup": [("I'll just deploy it by hand", (0.02, 0.01, 0.57, 0.24), "ink"),
                     ("one quick edit over SSH, nobody will know", (0.02, 0.26, 0.57, 0.49), "ink"),
                     ("forgot which of the 4 servers I touched", (0.02, 0.51, 0.57, 0.74), "ink"),
                     ("prod is down at 3 AM and I'm crying in the shower", (0.02, 0.76, 0.57, 0.99), "ink")],
    "pawn-stars": [("YOU WANT THE DB PASSWORD TO BE 'admin123'?", TOP, "classic"),
                   ("BEST I CAN DO IS THE PLAYBOOK TELLING YOU TO GO F*CK YOURSELF", BOTTOM, "classic")],
    "evil-kermit": [("ME: PICK A STRONG PASSWORD", (0.02, 0.62, 0.48, 0.98), "classic"),
                    ("ALSO ME, 3 SECONDS LATER: admin123", (0.52, 0.62, 0.98, 0.98), "classic")],
    "hide-pain-harold": [("EXPLAINING THAT 2 NODES ON 1 BOX ARE TOTALLY 2 SERVERS", (0.03, 0.01, 0.97, 0.20), "classic"),
                         ("*dies inside, keeps smiling*", (0.03, 0.80, 0.97, 0.99), "classic")],
    "mother-drowning": [("ME ON MY PHONE", (0.52, 0.02, 0.98, 0.12), "classic"),
                        ("MARIADB", (0.02, 0.50, 0.40, 0.58), "classic"),
                        ("MY DATA, NO BACKUPS", (0.10, 0.88, 0.90, 0.98), "classic")],
    "soldier-child": [("EVERY BOT ON THE INTERNET", (0.02, 0.02, 0.52, 0.15), "ink"),
                      ("UFW + INTERNAL NETWORK", (0.52, 0.14, 0.99, 0.30), "ink"),
                      ("MY SWEET LITTLE DATABASE", (0.50, 0.56, 0.99, 0.70), "ink")],
    "bike-fall": [("ssh root@IP reboot", (0.06, 0.01, 0.94, 0.10), "classic"),
                  ("forgot to enable docker at boot", (0.06, 0.345, 0.94, 0.44), "classic"),
                  ("why is the site dead?? (it isn't: restart: always)", (0.06, 0.68, 0.94, 0.78), "classic")],
    "trophy": [("THIS IS WHERE I'D PUT MY SECOND REAL SERVER", (0.03, 0.01, 0.97, 0.20), "classic"),
               ("IF MY CLIENT WASN'T A CHEAP BASTARD", (0.03, 0.80, 0.97, 0.99), "classic")],
    "waiting-skeleton": [("ME WAITING FOR make deploy", (0.03, 0.01, 0.97, 0.15), "classic"),
                         ("apt lock again, you absolute walnut", (0.03, 0.86, 0.97, 0.99), "classic")],
    "absolute-cinema": [("EVALUATOR TICKS EVERY BOX", TOP, "classic"),
                        ("ABSOLUTE F*CKING CINEMA", BOTTOM, "classic")],
    "flex-tape": [("MY DATABASE AFTER THE CRASH", (0.03, 0.01, 0.97, 0.16), "classic"),
                  ("make restore: THAT'S A LOT OF DAMAGE (FIXED)", (0.03, 0.84, 0.97, 0.99), "classic")],
    "buff-doge-cheems": [("2 NODES + LOAD BALANCER + CDN", (0.0, 0.0, 0.5, 0.22), "ink"),
                         ("MY ONE SWEATY SERVER SERVING 40 JPEGS", (0.5, 0.0, 1.0, 0.22), "ink")],
    "monkey-puppet": [("CHANGED THE DB PASSWORD IN .env AFTER THE FIRST DEPLOY", (0.03, 0.01, 0.97, 0.20), "classic"),
                      ("THE DATABASE: 'WHO?'", (0.03, 0.80, 0.97, 0.99), "classic")],
    "distracted-boyfriend": [("ME", (0.40, 0.02, 0.68, 0.17), "classic"),
                             ("ONE THICC SERVER I'VE BEEN FAITHFUL TO", (0.66, 0.02, 0.99, 0.24), "classic"),
                             ("2 NODES + A LOAD BALANCER", (0.01, 0.02, 0.30, 0.22), "classic")],
    "batman-slap": [("docker kill web-1", (0.04, 0.02, 0.46, 0.17), "ink"),
                    ("SHUT UP AND GET BACK TO WORK", (0.54, 0.02, 0.98, 0.17), "ink")],
    "futurama-fry": [("NOT SURE IF CDN", TOP, "classic"),
                     ("OR SOMEONE ELSE'S SERVER TAKING THE BEATING", BOTTOM, "classic")],
    "roll-safe": [("CAN'T GET HACKED THROUGH A PORT", TOP, "classic"),
                  ("THAT ISN'T OPEN (LIKE MY SOCIAL LIFE)", BOTTOM, "classic")],
    "one-does-not-simply": [("ONE DOES NOT SIMPLY OPEN PORT 3306", TOP, "classic"),
                            ("TO THE INTERNET AND NOT GET RAWDOGGED BY BOTS", BOTTOM, "classic")],
    "expanding-brain": [("SSH-ing in like it's 2009", (0.02, 0.02, 0.48, 0.22), "ink"),
                        ("a 300-line bash script held together by prayer", (0.02, 0.27, 0.48, 0.47), "ink"),
                        ("ansible-playbook", (0.02, 0.52, 0.48, 0.72), "ink"),
                        ("make deploy && go touch grass", (0.02, 0.77, 0.48, 0.97), "ink")],
    "mocking-spongebob": [("sEt tHe pAsSwOrD tO aDmIn", TOP, "classic"),
                          ("tHe pLaYbOoK rEfUsEs, sHiTlOrD", BOTTOM, "classic")],
    "ancient-aliens": [("THE DATA SURVIVES REBOOTS", TOP, "classic"),
                       ("BECAUSE IT'S ON A VOLUME, YOU ABSOLUTE WALNUT", BOTTOM, "classic")],
    "change-my-mind": [("2 NODES ON 1 BOX IS STILL 2 SERVERS", (0.45, 0.60, 0.86, 0.80), "ink")],
}


def fit(draw, text, box_w, box_h, style, start):
    """Largest font size whose wrapped text fits the box. Returns (font, lines)."""
    for size in range(start, 9, -2):
        font = ImageFont.truetype(FONT, size)
        words, lines, line = text.split(), [], ""
        for word in words:
            trial = f"{line} {word}".strip()
            if draw.textlength(trial, font=font) <= box_w:
                line = trial
            else:
                if line:
                    lines.append(line)
                line = word
        lines.append(line)
        height = len(lines) * size * 1.15
        widest = max(draw.textlength(item, font=font) for item in lines)
        if height <= box_h and widest <= box_w:
            return font, lines
    return font, lines


def caption(img, text, frac, style):
    draw = ImageDraw.Draw(img)
    w, h = img.size
    x0, y0, x1, y1 = frac[0] * w, frac[1] * h, frac[2] * w, frac[3] * h
    font, lines = fit(draw, text, x1 - x0, y1 - y0, style, int(w * 0.075))
    line_h = font.size * 1.15
    y = y0 + ((y1 - y0) - line_h * len(lines)) / 2
    for line in lines:
        x = x0 + ((x1 - x0) - draw.textlength(line, font=font)) / 2
        if style == "classic":
            draw.text((x, y), line, font=font, fill="white", stroke_width=max(2, font.size // 9), stroke_fill="black")
        else:
            draw.text((x, y), line, font=font, fill="black")
        y += line_h


def add_bars(img, top, bottom):
    w, h = img.size
    bar = int(w * 0.16)
    out = Image.new("RGB", (w, h + bar * ((top is not None) + (bottom is not None))), "white")
    y = 0
    if top:
        caption(out, top, (0.03, 0.0, 0.97, bar / out.height), "ink")
        y = bar
    out.paste(img, (0, y))
    if bottom:
        caption(out, bottom, (0.03, (y + h) / out.height, 0.97, 1.0), "ink")
    return out


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, items in CAPTIONS.items():
        img = Image.open(SRC / f"{name}.jpg").convert("RGB")
        scale = 1100 / img.width if img.width < 1100 else 1
        if scale > 1:
            img = img.resize((int(img.width * scale), int(img.height * scale)), Image.LANCZOS)
        if name in BARS:
            img = add_bars(img, *BARS[name])
        for text, frac, style in items:
            caption(img, text, frac, style)
        img = img.resize((WIDTH, int(img.height * WIDTH / img.width)), Image.LANCZOS)
        img.save(OUT / f"{name}.jpg", quality=88, optimize=True)
        print("wrote", name)


if __name__ == "__main__":
    main()
