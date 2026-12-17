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


def chart(img: Image.Image, top: float, bottom: float) -> None:
    """A row of the icon's resource meters, frosted, across the lower part."""
    w, h = img.size
    heights = [0.55, 0.80, 0.40, 0.65, 0.95, 0.50, 0.70, 0.35,
               0.85, 0.60, 0.45, 0.75, 0.55, 0.90, 0.40, 0.65]
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    step = w / len(heights)
    bar = step * 0.6
    for i, height in enumerate(heights):
        colour = METERS[i % len(METERS)][0]
        x = i * step + (step - bar) / 2
        d.rounded_rectangle(
            [x, bottom - (bottom - top) * height, x + bar, h + bar],
            radius=bar / 2, fill=colour + (90,))
    img.alpha_composite(layer.filter(ImageFilter.GaussianBlur(w * 0.012)))


def centred(d: ImageDraw.ImageDraw, w: int, y: float, text: str,
            f: ImageFont.FreeTypeFont, fill) -> float:
    left, top, right, bottom = d.textbbox((0, 0), text, font=f)
    d.text(((w - (right - left)) / 2 - left, y - top), text, font=f, fill=fill)
    return y + (bottom - top)


def render(w: int, h: int, lang: str) -> Image.Image:
    img = background(w, h)
    square = w == h
    chart(img, h * 0.74, h * 0.92)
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
