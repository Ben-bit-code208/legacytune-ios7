#!/usr/bin/env python3
"""Generate LegacyTune app icons + launch images (own design, no Spotify logo).

Dark rounded square, green ring with a white music note drawn from
primitives. Requires Pillow; the generated PNGs are committed, so CI
does not need to run this.
"""
import pathlib

from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
RES = ROOT / "Resources"
BG = (18, 18, 20, 255)
GREEN = (30, 215, 96, 255)
WHITE = (255, 255, 255, 255)


def draw_icon(size):
    scale = 4
    s = size * scale
    img = Image.new("RGBA", (s, s), BG)
    d = ImageDraw.Draw(img)
    # Green ring.
    m = int(s * 0.14)
    d.ellipse([m, m, s - m, s - m], outline=GREEN, width=max(2, int(s * 0.055)))
    # Music note: stem, beam, two note heads.
    x0, y0 = int(s * 0.42), int(s * 0.30)
    x1, y1 = int(s * 0.66), int(s * 0.62)
    w = max(2, int(s * 0.045))
    d.line([x0, y0, x0, y1], fill=WHITE, width=w)
    d.line([x1, int(s * 0.24), x1, int(s * 0.56)], fill=WHITE, width=w)
    d.polygon([(x0, y0), (x1, int(s * 0.24)), (x1, int(s * 0.36)),
               (x0, int(s * 0.42))], fill=WHITE)
    for cx, cy in [(x0, y1), (x1, int(s * 0.56))]:
        r = int(s * 0.085)
        d.ellipse([cx - r, cy - int(r * 0.75), cx + r, cy + int(r * 0.75)],
                  fill=WHITE)
    return img.resize((size, size), Image.LANCZOS)


def draw_launch(width, height):
    img = Image.new("RGBA", (width, height), BG)
    icon_size = min(width, height) // 2
    icon = draw_icon(icon_size)
    img.alpha_composite(icon, ((width - icon_size) // 2,
                               (height - icon_size) // 2))
    return img


ICONS = {
    "Icon.png": 57, "Icon@2x.png": 114,
    "Icon-60@2x.png": 120, "Icon-60@3x.png": 180,
    "Icon-72.png": 72, "Icon-72@2x.png": 144,
    "Icon-76.png": 76, "Icon-76@2x.png": 152,
}
LAUNCH = {
    "Default.png": (320, 480),
    "Default@2x.png": (640, 960),
    "Default-568h@2x.png": (640, 1136),
}


def main():
    RES.mkdir(exist_ok=True)
    for name, size in ICONS.items():
        draw_icon(size).save(RES / name)
        print(name, size)
    for name, (w, h) in LAUNCH.items():
        draw_launch(w, h).save(RES / name)
        print(name, w, h)


if __name__ == "__main__":
    main()
