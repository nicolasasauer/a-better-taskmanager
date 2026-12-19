"""Draws the Microsoft Store display images (1:1 box art and 2:3 poster) in
English and German, from the app icon. Run from the repository root:

    python3 tools/make_store_images.py

Needs Pillow and Flutter (its Roboto font is used, as in the app).
"""

import shutil
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

from make_icon import METERS, draw as draw_icon

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "store" / "images"

NAME = "GlassTask"
TAGLINE = {
    "en": ["Your PC was slow?", "Find out why."],
    "de": ["Dein PC war langsam?", "Finde heraus, warum."],
}
FORMATS = {"box-art-1x1": (2160, 2160), "poster-2x3": (1440, 2160)}

# The app's dark surface and accent colours.
TOP, BOTTOM = (23, 30, 52), (11, 14, 24)
TEXT, MUTED = (240, 243, 250), (170, 182, 210)


def fonts_dir() -> Path:
    flutter = shutil.which("flutter")
    if flutter is None:
        raise SystemExit("Flutter not found: its Roboto font is needed")
    path = Path(flutter).resolve().parent / "cache" / "artifacts" / "material_fonts"
    if not path.is_dir():
        raise SystemExit(f"Roboto not found in {path}: run 'flutter precache'")
    return path


def font(name: str, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(fonts_dir() / f"Roboto-{name}.ttf"), size)


def background(w: int, h: int) -> Image.Image:
    img = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / h
        d.line([(0, y), (w, y)],
               fill=tuple(round(a + (b - a) * t) for a, b in zip(TOP, BOTTOM)))
    return img


# One soft usage line per resource (CPU, memory, disk, network), each in its
# own lane so they never cross: x and y as shares of the width and the lane.
LANES = [
    [(0, 0.70), (0.1, 0.60), (0.2, 0.68), (0.3, 0.52), (0.4, 0.60), (0.48, 0.00),
     (0.56, 0.35), (0.66, 0.58), (0.78, 0.50), (0.9, 0.62), (1, 0.55)],
    [(0, 0.55), (0.15, 0.48), (0.3, 0.55), (0.45, 0.40), (0.55, 0.36), (0.7, 0.45),
     (0.85, 0.35), (1, 0.42)],
    [(0, 0.60), (0.12, 0.45), (0.25, 0.60), (0.38, 0.30), (0.5, 0.55), (0.62, 0.45),
     (0.75, 0.62), (0.88, 0.35), (1, 0.50)],
    [(0, 0.60), (0.1, 0.55), (0.22, 0.25), (0.3, 0.62), (0.45, 0.58), (0.58, 0.20),
     (0.66, 0.60), (0.8, 0.55), (1, 0.45)],
]


def smooth(points: list, steps: int = 12) -> list:
    """A Catmull-Rom curve through the points."""
    padded = [points[0]] + points + [points[-1]]
    out = []
    for i in range(1, len(padded) - 2):
        p0, p1, p2, p3 = padded[i - 1:i + 3]
        for k in range(steps):
            t = k / steps
            out.append(tuple(
                0.5 * (2 * p1[j] + (p2[j] - p0[j]) * t
                       + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t * t
                       + (3 * p1[j] - p0[j] - 3 * p2[j] + p3[j]) * t ** 3)
                for j in range(2)))
    return out + [points[-1]]


def chart(img: Image.Image, top: float, bottom: float) -> None:
    """Soft usage lines in the icon's meter colours across the lower part."""
    w = img.width
    lane = (bottom - top) / len(LANES)
    for i, ((colour, _), points) in enumerate(zip(METERS, LANES)):
        y0 = top + i * lane
        pts = smooth([(w * x, y0 + lane * 0.9 * y) for x, y in points])
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        if i == 0:  # a faint area under the CPU line, which has the spike
            d.polygon(pts + [(w, img.height), (0, img.height)], fill=colour + (35,))
            img.alpha_composite(layer.filter(ImageFilter.GaussianBlur(w * 0.01)))
            layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
            d = ImageDraw.Draw(layer)
        d.line(pts, fill=colour + (200,), width=round(w * 0.012), joint="curve")
        img.alpha_composite(layer.filter(ImageFilter.GaussianBlur(w * 0.006)))


def centred(d: ImageDraw.ImageDraw, w: int, y: float, text: str,
            f: ImageFont.FreeTypeFont, fill) -> float:
    left, top, right, bottom = d.textbbox((0, 0), text, font=f)
    d.text(((w - (right - left)) / 2 - left, y - top), text, font=f, fill=fill)
    return y + (bottom - top)


def render(w: int, h: int, lang: str) -> Image.Image:
    img = background(w, h)
    square = w == h
    chart(img, h * (0.74 if square else 0.70), h * 0.92)
    d = ImageDraw.Draw(img)
    icon = round(w * (0.30 if square else 0.40))
    y = h * (0.12 if square else 0.16)
    img.alpha_composite(draw_icon(icon), ((w - icon) // 2, round(y)))
    y += icon + w * 0.06
    y = centred(d, w, y, NAME, font("Bold", round(w * 0.072)), TEXT)
    y += w * 0.05
    for line in TAGLINE[lang]:
        y = centred(d, w, y, line, font("Medium", round(w * 0.048)), MUTED)
        y += w * 0.022
    return img.convert("RGB")


def main():
    for lang in TAGLINE:
        folder = OUT / lang
        folder.mkdir(parents=True, exist_ok=True)
        for name, (w, h) in FORMATS.items():
            render(w, h, lang).save(folder / f"{name}.png", optimize=True)


if __name__ == "__main__":
    main()
