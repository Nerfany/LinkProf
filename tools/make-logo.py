#!/usr/bin/env python3
"""Generate the 400x400 square project logos.

assets/logo-400.png       flask + chain links + "LinkProf" wordmark (README, social preview)
assets/logo-icon-400.png  flask + chain links only, larger (CurseForge/Wago project logo,
                          where the image is shown small and a wordmark is unreadable)
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SIZE = 400
ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "logo-400.png"
OUT_ICON = ROOT / "assets" / "logo-icon-400.png"

BG_TOP = (18, 33, 46)
BG_BOTTOM = (28, 58, 77)
GOLD = (232, 180, 74)
GOLD_DARK = (196, 146, 52)
LINK = (140, 200, 230)


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def render(wordmark: bool) -> Image.Image:
    img = Image.new("RGB", (SIZE, SIZE), BG_TOP)
    d = ImageDraw.Draw(img)
    for y in range(SIZE):
        d.line([(0, y), (SIZE - 1, y)], fill=lerp(BG_TOP, BG_BOTTOM, y / (SIZE - 1)))

    # subtle inner border
    d.rounded_rectangle([10, 10, SIZE - 11, SIZE - 11], radius=48, outline=(46, 84, 108), width=4)

    # Erlenmeyer flask. Icon-only variant is drawn larger and centred so it stays
    # readable at small sizes; the wordmark variant sits above the title.
    cx = SIZE // 2
    if wordmark:
        scale, shift = 1.0, 0
    else:
        scale, shift = 1.35, 30
    neck_w = int(34 * scale)
    top_y = int(78 * scale) + shift - 40
    neck_y = int(132 * scale) + shift - 40
    bottom_y = int(268 * scale) + shift - 40
    body_w = int(86 * scale)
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
    d.rounded_rectangle(
        [cx - neck_w - 8, top_y - 10, cx + neck_w + 8, top_y + 4], radius=6, fill=GOLD_DARK
    )
    # liquid line
    d.polygon(
        [
            (cx - neck_w, neck_y + int(34 * scale)),
            (cx + neck_w, neck_y + int(34 * scale)),
            (cx + body_w, bottom_y),
            (cx - body_w, bottom_y),
        ],
        fill=GOLD_DARK,
    )
    # bubbles
    for bx, by, br in [(-34, 232, 10), (8, 214, 7), (40, 240, 12), (-6, 250, 6)]:
        bx, by, br = int(bx * scale), int(by * scale) + shift - 40, int(br * scale)
        d.ellipse([cx + bx - br, by - br, cx + bx + br, by + br], fill=BG_TOP)
    # chain-link motif across the flask neck (the "link" in LinkProf)
    lx, ly, lw = int(62 * scale), neck_y + int(18 * scale), int(44 * scale)
    lh = int(16 * scale)
    d.rounded_rectangle([cx - lx, ly, cx - lx + lw, ly + lh], radius=8, outline=LINK, width=4)
    d.rounded_rectangle([cx + lx - lw, ly, cx + lx, ly + lh], radius=8, outline=LINK, width=4)
    d.line([cx - lx + lw, ly + lh // 2, cx + lx - lw, ly + lh // 2], fill=LINK, width=4)

    if wordmark:
        font_path = "/usr/share/fonts/TTF/DejaVuSans-Bold.ttf"
        font = ImageFont.truetype(font_path, 56)
        text = "LinkProf"
        bbox = d.textbbox((0, 0), text, font=font)
        tw = bbox[2] - bbox[0]
        d.text(((SIZE - tw) // 2 - bbox[0], 300 - bbox[1]), text, font=font, fill=(238, 244, 248))

    return img


def main():
    OUT.parent.mkdir(parents=True, exist_ok=True)
    for img, out in ((render(True), OUT), (render(False), OUT_ICON)):
        img.save(out, "PNG")
        print(f"wrote {out} ({img.size[0]}x{img.size[1]})")


if __name__ == "__main__":
    main()
