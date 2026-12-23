"""Draws the app icon and writes the macOS .icns and Windows .ico. Needs Pillow: python assets/make-icons.py"""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SIZE, SCALE = 1024, 2
CLAUDE, CLAY, INK, TRACK, GREEN = (0xD9, 0x77, 0x57), (0x9A, 0x4A, 0x30), (0x14, 0x12, 0x10), (0x4A, 0x45, 0x3E), (0x4C, 0xC3, 0x8A)


def icon(margin):
    """An orange screen with the island hanging from its top edge: a status dot left, a usage ring right."""
    n = SIZE * SCALE
    u = (n - 2 * margin * SCALE) / 100  # one percent of the tile
    at = lambda *xy: [margin * SCALE + v * u for v in xy]
    shade = Image.new("RGB", (1, n))
    for y in range(n):
        shade.putpixel((0, y), tuple(round(a + (b - a) * y / n) for a, b in zip(CLAUDE, CLAY)))
    tile = shade.resize((n, n))
    draw = ImageDraw.Draw(tile)
    draw.rounded_rectangle(at(12, -20, 88, 54), radius=20 * u, fill=INK)
    draw.ellipse(at(22, 17, 42, 37), fill=GREEN)
    draw.arc(at(55, 14, 81, 40), 0, 360, fill=TRACK, width=round(6.5 * u))
    draw.arc(at(55, 14, 81, 40), -90, 150, fill=CLAUDE, width=round(6.5 * u))
    mask = Image.new("L", (n, n))
    ImageDraw.Draw(mask).rounded_rectangle(at(0, 0, 100, 100), radius=22.5 * u, fill=255)
    tile.putalpha(mask)
    return tile.resize((SIZE, SIZE), Image.LANCZOS)


mac = icon(margin=100)  # Apple's grid leaves a border around the tile; Windows icons fill theirs.
mac.save(ROOT / "assets/icon.png")
mac.save(ROOT / "macos/Resources/AppIcon.icns")
icon(margin=0).save(ROOT / "windows/Seshicator.ico", sizes=[(s, s) for s in (16, 20, 24, 32, 40, 48, 64, 256)])
