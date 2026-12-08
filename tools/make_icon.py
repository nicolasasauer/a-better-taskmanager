"""Draws the app icon (a usage chart on a blue tile) and writes it in every
size the platforms need. Run from the repository root:

    python3 tools/make_icon.py

Needs Pillow.
"""

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "app"
SIZE = 1024
SCALE = 4  # supersampling for smooth edges

# The usage line, as (x, y) in 0..1 of the plot: calm, a spike, calm again.
LINE = [
    (0.00, 0.70), (0.12, 0.62), (0.22, 0.68), (0.32, 0.55), (0.40, 0.60),
    (0.48, 0.18), (0.56, 0.30), (0.64, 0.50), (0.74, 0.44), (0.86, 0.58),
    (1.00, 0.40),
]


def lerp(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def draw(size: int) -> Image.Image:
    s = size * SCALE
    top, bottom = (37, 99, 235), (30, 58, 138)  # blue 600 -> 900
    tile = Image.new("RGBA", (s, s))
    grad = ImageDraw.Draw(tile)
    for y in range(s):
        grad.line([(0, y), (s, y)], fill=lerp(top, bottom, y / s) + (255,))
    mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, s - 1, s - 1], radius=round(s * 0.22), fill=255
    )
    icon = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    icon.paste(tile, (0, 0), mask)

    layer = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    left, right = s * 0.16, s * 0.84
    ptop, pbottom = s * 0.20, s * 0.80
    pts = [(left + (right - left) * x, ptop + (pbottom - ptop) * y)
           for x, y in LINE]
    d.polygon(pts + [(right, pbottom), (left, pbottom)],
              fill=(255, 255, 255, 70))
    width = round(s * (0.055 if size >= 48 else 0.075))
    d.line(pts, fill=(255, 255, 255, 255), width=width, joint="curve")
    r = width * 0.5
    for x, y in (pts[0], pts[-1]):
        d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 255, 255))
    # The newest point, as in the app's charts.
    x, y = pts[-1]
    r = width * 1.3
    d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 255, 255))
    r = width * 0.7
    d.ellipse([x - r, y - r, x + r, y + r], fill=(251, 179, 21, 255))
    icon.alpha_composite(layer)
    return icon.resize((size, size), Image.LANCZOS)


def main():
    master = draw(SIZE)
    assets = APP / "assets" / "icon"
    assets.mkdir(parents=True, exist_ok=True)
    draw(256).save(assets / "app_icon.png")

    # Windows: one .ico with the sizes Explorer and the taskbar use.
    sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
    images = [draw(n) for n in sizes]
    images[-1].save(
        APP / "windows" / "runner" / "resources" / "app_icon.ico",
        sizes=[(n, n) for n in sizes],
        append_images=images[:-1],
    )

    # Android launcher icons.
    for folder, n in [("mdpi", 48), ("hdpi", 72), ("xhdpi", 96),
                      ("xxhdpi", 144), ("xxxhdpi", 192)]:
        draw(n).save(
            APP / "android" / "app" / "src" / "main" / "res"
            / f"mipmap-{folder}" / "ic_launcher.png"
        )

    # macOS: the tile sits on Apple's icon grid (824 of 1024, centred), so it
    # lines up with the other icons in the Dock.
    mac = APP / "macos" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    for n in [16, 32, 64, 128, 256, 512, 1024]:
        inner = round(n * 824 / 1024)
        canvas = Image.new("RGBA", (n, n), (0, 0, 0, 0))
        offset = (n - inner) // 2
        canvas.alpha_composite(draw(inner), (offset, offset))
        canvas.save(mac / f"app_icon_{n}.png")

    master.save(ROOT / "docs" / "icon.png")


if __name__ == "__main__":
    main()
