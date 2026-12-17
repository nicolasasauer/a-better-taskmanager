"""Draws the app icon and writes it in every size the platforms need. Run from
the repository root:

    python3 tools/make_icon.py

Needs Pillow.

The icon: four resource meters (CPU, memory, disk, network in the app's chart
colours) behind frosted glass, with one clear pane through which they are
sharp. The blurred meters keep the icon readable in the taskbar, the pane
carries the "glass" of the name.
"""

from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "app"
SIZE = 1024

# Tile gradient (top -> bottom) and the light chart colours of the app.
TOP, BOTTOM = (22, 30, 64), (8, 12, 28)
METERS = [  # (colour, height as share of the tile)
    ((37, 125, 224), 0.46),  # CPU
    ((244, 114, 48), 0.62),  # memory
    ((0, 184, 148), 0.36),   # disk
    ((242, 166, 0), 0.54),   # network
]
PANE = (0.10, 0.10, 0.66, 0.58)  # clear glass, as x0, y0, x1, y1
BLUR = 0.045      # blur radius of the frosted part, as share of the tile
FROST = 12        # alpha of the light veil over the frosted part
GLOW = 170        # opacity of the blurred meters in percent (over 100 makes them denser)


def rounded_mask(s, box, radius):
    mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius=radius, fill=255)
    return mask


def draw(size: int) -> Image.Image:
    s = min(size * 4, 2048)  # supersampling for smooth edges
    tile_mask = rounded_mask(s, [0, 0, s - 1, s - 1], round(s * 0.22))

    grad = Image.linear_gradient("L").resize((s, s))
    tile = Image.composite(Image.new("RGBA", (s, s), BOTTOM + (255,)),
                           Image.new("RGBA", (s, s), TOP + (255,)), grad)

    meters = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(meters)
    w, bottom = s * 0.13, s * 0.80
    for i, (colour, height) in enumerate(METERS):
        x = s * (0.17 + i * 0.18)
        d.rounded_rectangle([x, bottom - s * height, x + w, bottom],
                            radius=w / 2, fill=colour + (255,))

    sharp = tile.copy()
    sharp.alpha_composite(meters)
    sharp = ImageEnhance.Color(sharp).enhance(1.15)

    # Frosted everywhere: blurred meters under a light veil (blurred at a
    # quarter of the size, which looks the same and is much faster).
    q = max(s // 4, 1)
    blurred = (meters.resize((q, q))
               .filter(ImageFilter.GaussianBlur(s * BLUR / 4))
               .resize((s, s), Image.BICUBIC))
    blurred.putalpha(blurred.getchannel("A").point(
        lambda v: min(255, v * GLOW // 100)))
    icon = tile.copy()
    icon.alpha_composite(blurred)
    veil = Image.new("RGBA", (s, s), (200, 210, 235, 0))
    veil.putalpha(tile_mask.point(lambda v: v * FROST // 255))
    icon.alpha_composite(veil)

    # The clear pane: shadow, sharp content, glare, bright edge.
    x0, y0, x1, y1 = [round(v * s) for v in PANE]
    radius = round(s * 0.09)
    pane = rounded_mask(s, [x0, y0, x1, y1], radius)
    shadow = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    shadow.putalpha(rounded_mask(
        s, [x0, y0 + s * 0.015, x1, y1 + s * 0.03], radius
    ).point(lambda v: v * 115 // 255))
    icon.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(s * 0.02)))
    icon.paste(sharp, (0, 0), pane)
    glare = Image.new("L", (s, s), 0)
    pw, ph = x1 - x0, y1 - y0
    ImageDraw.Draw(glare).polygon(
        [(x0, y0 + ph * 0.55), (x0 + pw * 0.55, y0),
         (x0 + pw * 0.75, y0), (x0, y0 + ph * 0.8)], fill=45)
    light = Image.new("RGBA", (s, s), (255, 255, 255, 0))
    light.putalpha(ImageChops.multiply(glare, pane))
    icon.alpha_composite(light)
    edge = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    ImageDraw.Draw(edge).rounded_rectangle(
        [x0, y0, x1, y1], radius=radius, outline=(255, 255, 255, 220),
        width=round(s * (0.010 if size >= 48 else 0.016)))
    icon.alpha_composite(edge)

    out = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    out.paste(icon, (0, 0), tile_mask)
    return out.resize((size, size), Image.LANCZOS)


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
