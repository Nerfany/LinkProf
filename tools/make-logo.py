#!/usr/bin/env python3
"""Generate assets/logo-400.png, the 400x400 project logo for CurseForge/Wago."""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SIZE = 400
ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "logo-400.png"

BG_TOP = (18, 33, 46)
BG_BOTTOM = (28, 58, 77)
GOLD = (232, 180, 74)
GOLD_DARK = (196, 146, 52)
LINK = (140, 200, 230)


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def main():
    img = Image.new("RGB", (SIZE, SIZE), BG_TOP)
    d = ImageDraw.Draw(img)
    for y in range(SIZE):
        d.line([(0, y), (SIZE - 1, y)], fill=lerp(BG_TOP, BG_BOTTOM, y / (SIZE - 1)))

    # subtle inner border
    d.rounded_rectangle([10, 10, SIZE - 11, SIZE - 11], radius=48, outline=(46, 84, 108), width=4)

    # Erlenmeyer flask
    cx = SIZE // 2
    neck_w = 34
    top_y, neck_y, bottom_y = 78, 132, 268
    body_w = 86
    d.polygon(
        [
            (cx - neck_w, top_y),
            (cx + neck_w, top_y),
            (cx + neck_w, neck_y),
            (cx + body_w, bottom_y),
            (cx - body_w, bottom_y),
            (cx - neck_w, neck_y),
        ],
        fill=GOLD,
    )
    # rim
    d.rounded_rectangle([cx - neck_w - 8, top_y - 10, cx + neck_w + 8, top_y + 4], radius=6, fill=GOLD_DARK)
    # liquid line
    d.polygon(
        [
            (cx - neck_w, neck_y + 34),
            (cx + neck_w, neck_y + 34),
            (cx + body_w, bottom_y),
            (cx - body_w, bottom_y),
        ],
        fill=GOLD_DARK,
    )
    # bubbles
    for bx, by, br in [(-34, 232, 10), (8, 214, 7), (40, 240, 12), (-6, 250, 6)]:
        d.ellipse([cx + bx - br, by - br, cx + bx + br, by + br], fill=BG_TOP)
    # chain-link motif across the flask neck (the "link" in ProfLink)
    d.rounded_rectangle([cx - 62, 150, cx - 18, 166], radius=8, outline=LINK, width=4)
    d.rounded_rectangle([cx + 18, 150, cx + 62, 166], radius=8, outline=LINK, width=4)
    d.line([cx - 18, 158, cx + 18, 158], fill=LINK, width=4)

    # title
    font_path = "/usr/share/fonts/TTF/DejaVuSans-Bold.ttf"
    font = ImageFont.truetype(font_path, 56)
    text = "ProfLink"
    bbox = d.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    d.text(((SIZE - tw) // 2 - bbox[0], 300 - bbox[1]), text, font=font, fill=(238, 244, 248))

    OUT.parent.mkdir(parents=True, exist_ok=True)
    img.save(OUT, "PNG")
    print(f"wrote {OUT} ({img.size[0]}x{img.size[1]})")


if __name__ == "__main__":
    main()
