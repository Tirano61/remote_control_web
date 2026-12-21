#!/usr/bin/env python3
"""Web icons of the console, made from assets/icon/icon.png.

    python tool/web_icons/generate_web_icons.py           # writes them
    python tool/web_icons/generate_web_icons.py --check   # checks the ones in web/

Needs Pillow (`pip install Pillow`); nothing in the build or the CI runs it. What
each file is for, and when to run this: docs/CORPORATE_BRANDING.md.

The icons are the source scaled down, nothing else: no crop, no padding, no new
colour. Before writing anything it checks that the source can be used whole as a
maskable icon, that is, that the drawing stays inside the circle a launcher keeps
whatever shape it cuts.
"""

import argparse
import math
import pathlib
import statistics
import sys

from PIL import Image, ImageChops, ImageStat

ROOT = pathlib.Path(__file__).resolve().parents[2]
SOURCE = ROOT / "assets" / "icon" / "icon.png"

# File (from the repository root) -> side in pixels.
OUTPUTS = {
    "web/favicon.png": 32,
    "web/icons/Icon-192.png": 192,
    "web/icons/Icon-512.png": 512,
    "web/icons/Icon-maskable-192.png": 192,
    "web/icons/Icon-maskable-512.png": 512,
}

# A maskable icon may be cut to any shape that contains the circle of this
# radius, a fraction of the side, around its centre (the "safe zone" of the W3C
# manifest specification).
SAFE_ZONE_RADIUS = 0.40

# How far, summed over R, G and B, a pixel has to be from the background colour
# to count as part of the drawing. The background of the source has some noise
# (a couple of units); the drawing is white.
CONTENT_THRESHOLD = 60

# Mean difference per channel, in 0-255 units, allowed by --check between an
# icon in web/ and the one this script would write now.
CHECK_TOLERANCE = 2.0


def fail(message):
    sys.exit(f"generate_web_icons: {message}")


def load_source():
    if not SOURCE.is_file():
        fail(f"no existe {SOURCE.relative_to(ROOT)}")
    image = Image.open(SOURCE)
    if image.width != image.height:
        fail(f"el origen tiene que ser cuadrado, es {image.width}x{image.height}")
    if image.width < max(OUTPUTS.values()):
        fail(f"el origen tiene que medir al menos {max(OUTPUTS.values())} px")
    if image.mode in ("RGBA", "LA", "PA") or "transparency" in image.info:
        alpha = image.convert("RGBA").getchannel("A")
        if alpha.getextrema()[0] < 255:
            fail("el origen tiene transparencias: un icono maskable tiene que ser opaco hasta el borde")
    return image.convert("RGB")


def background_colour(image):
    """Median of the pixels of the border: the colour the drawing sits on."""
    pixels = image.load()
    side = image.width
    border = [pixels[x, y] for x in range(side) for y in (0, side - 1)]
    border += [pixels[x, y] for y in range(side) for x in (0, side - 1)]
    return tuple(int(statistics.median(p[i] for p in border)) for i in range(3))


def content_radius(image, background):
    """Distance from the centre to the farthest pixel of the drawing, as a
    fraction of the side."""
    pixels = image.load()
    side = image.width
    centre = (side - 1) / 2
    farthest = 0.0
    for y in range(side):
        for x in range(side):
            r, g, b = pixels[x, y]
            if abs(r - background[0]) + abs(g - background[1]) + abs(b - background[2]) > CONTENT_THRESHOLD:
                farthest = max(farthest, math.hypot(x - centre, y - centre))
    return farthest / side


def scaled(image, side):
    return image.resize((side, side), Image.Resampling.LANCZOS, reducing_gap=3.0)


def mean_difference(a, b):
    channels = ImageStat.Stat(ImageChops.difference(a, b)).mean
    return sum(channels) / len(channels)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="only check the icons in web/")
    options = parser.parse_args()

    source = load_source()
    background = background_colour(source)
    radius = content_radius(source, background)
    print(f"Origen: {SOURCE.relative_to(ROOT).as_posix()}, {source.width}x{source.height}, "
          f"fondo #{background[0]:02X}{background[1]:02X}{background[2]:02X}")
    print(f"Dibujo hasta {radius:.3f} del lado desde el centro; zona segura maskable: {SAFE_ZONE_RADIUS:.3f}")
    if radius > SAFE_ZONE_RADIUS:
        fail("el dibujo sale de la zona segura: un lanzador podria recortarlo. "
             "Hace falta un origen con mas margen (docs/CORPORATE_BRANDING.md)")

    problems = 0
    for name, side in OUTPUTS.items():
        target = ROOT / name
        expected = scaled(source, side)
        if not options.check:
            target.parent.mkdir(parents=True, exist_ok=True)
            expected.save(target, format="PNG", optimize=True)
            print(f"  {name}: {side}x{side}, {target.stat().st_size} bytes")
            continue
        if not target.is_file():
            print(f"  {name}: falta")
            problems += 1
            continue
        current = Image.open(target)
        if current.size != (side, side):
            print(f"  {name}: mide {current.width}x{current.height}, tiene que medir {side}x{side}")
            problems += 1
            continue
        difference = mean_difference(current.convert("RGB"), expected)
        ok = difference <= CHECK_TOLERANCE
        problems += 0 if ok else 1
        print(f"  {name}: {'ok' if ok else 'no sale del origen actual'} (diferencia media {difference:.2f})")

    if problems:
        fail(f"{problems} icono(s) no corresponden a {SOURCE.relative_to(ROOT).as_posix()}: "
             "vuelve a generarlos sin --check")


if __name__ == "__main__":
    main()
