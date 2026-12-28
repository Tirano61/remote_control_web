"""Builds the screenshots of AYUDA, assets/help/*.webp, from raw captures.

    python tool/help/make_help_images.py [--tablet <dir>] --web <dir> [--check]

--tablet  PNG screenshots of the tablet (1200 x 1920, the T10A), taken with
          `adb exec-out screencap -p`; the names are those of TABLET below.
          Without it, the images of the tablet are left as they are.
--web     the output of tool/help/capture_web.js: web-*.png and boxes.json.
--check   only says which outputs are missing or differ in size; writes nothing.

Each image is cropped to what the step is about, gets an orange frame around
what has to be pressed (the orange of the Balanzas Hook logo), and is scaled
down. What identifies a real tablet (its public id and its name) is pixelated.
Needs Pillow.
"""

import argparse
import json
import os
import sys

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "help")
ORANGE = (233, 82, 29)

# name: (source, crop (left, top, right, bottom), frames, hidden, width)
# Coordinates of the T10A screen, 1200 x 1920.
TABLET = {
    "tablet-buscar-app": ("t03-buscar-asistencia.png", (0, 40, 1200, 380), [(16, 180, 228, 330)], [], 600),
    "tablet-activar": ("e01-activar.png", (230, 540, 970, 1400), [(284, 1306, 916, 1368)], [], 520),
    "tablet-pantalla-principal": (
        "t00-actual.png", (230, 540, 970, 1380), [(300, 1100, 520, 1172)],
        [(300, 900, 700, 966), (300, 1012, 760, 1078)], 520,
    ),
    "tablet-configuracion": ("t04-ajustes.png", (0, 40, 1200, 1560), [(20, 1410, 1180, 1522)], [], 560),
    "tablet-accesibilidad": ("t05-accesibilidad.png", (0, 40, 1200, 760), [(20, 526, 1180, 618)], [], 600),
    "tablet-servicio": ("t06-servicio-produccion.png", (0, 40, 1200, 1000), [(36, 336, 1176, 458)], [], 600),
    "tablet-aviso": ("t10-ahora.png", (184, 514, 1016, 1370), [(196, 1102, 1004, 1182)], [], 520),
}

# name: (crop, max width). The frame comes from boxes.json. A dialog is trimmed to
# its own surface (DIALOGS).
# Coordinates of the browser window, 1440 x 900.
WEB = {
    "web-01-administracion": ((0, 0, 1440, 640), 1100),
    "web-02-nuevo-dispositivo": ((410, 140, 1030, 760), 760),
    "web-03-dispositivo-creado": ((410, 230, 1030, 640), 760),
    "web-04-codigo": ((420, 150, 1020, 760), 760),
    "web-05-panel": ((0, 60, 1440, 700), 1100),
    "web-06-ficha": ((0, 60, 1440, 900), 1100),
    "web-07-tomar-solicitud": ((0, 170, 1440, 660), 1100),
    "web-08-iniciar-asistencia": ((0, 170, 1440, 660), 1100),
    "web-09-asistencia": ((0, 60, 1440, 900), 1100),
    "web-10-reenrolar": ((420, 140, 1020, 860), 760),
    "web-11-aplicaciones": ((420, 60, 1020, 860), 760),
}


DIALOGS = {"web-02-nuevo-dispositivo", "web-03-dispositivo-creado", "web-04-codigo", "web-10-reenrolar", "web-11-aplicaciones", "tablet-aviso"}


def frame(draw, box, scale):
    left, top, right, bottom = box
    pad = 6
    draw.rounded_rectangle(
        (left - pad, top - pad, right + pad, bottom + pad),
        radius=12,
        outline=ORANGE,
        width=max(4, round(5 / scale)),
    )


def pixelate(image, box):
    region = image.crop(box)
    small = region.resize((max(1, region.width // 18), max(1, region.height // 18)), Image.BILINEAR)
    image.paste(small.resize(region.size, Image.NEAREST), box)


def dialog_bounds(image, crop):
    """The light surface of a dialog inside `crop`, without the dimmed page around."""
    region = image.crop(crop).convert("L")
    width, height = region.size
    pixels = region.load()

    def light(count, total):
        return count > total * 0.5

    columns = [x for x in range(width) if light(sum(pixels[x, y] > 228 for y in range(0, height, 4)), height / 4)]
    rows = [y for y in range(height) if light(sum(pixels[x, y] > 228 for x in range(0, width, 4)), width / 4)]
    if not columns or not rows:
        return crop
    margin = 2
    return (
        max(crop[0], crop[0] + columns[0] - margin),
        max(crop[1], crop[1] + rows[0] - margin),
        min(crop[2], crop[0] + columns[-1] + 1 + margin),
        min(crop[3], crop[1] + rows[-1] + 1 + margin),
    )


def build(source, crop, frames, hidden, width, trim=False):
    image = Image.open(source).convert("RGB")
    if trim:
        crop = dialog_bounds(image, crop)
    for box in hidden:
        pixelate(image, box)
    scale = width / (crop[2] - crop[0])
    draw = ImageDraw.Draw(image)
    for box in frames:
        frame(draw, box, scale)
    image = image.crop(crop)
    if image.width > width:
        image = image.resize((width, round(image.height * width / image.width)), Image.LANCZOS)
    return image


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--tablet")
    parser.add_argument("--web", required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    with open(os.path.join(args.web, "boxes.json"), encoding="utf-8") as handle:
        boxes = json.load(handle)

    jobs = {}
    for name, (source, crop, frames, hidden, width) in (TABLET if args.tablet else {}).items():
        jobs[name] = (os.path.join(args.tablet, source), crop, frames, hidden, width, name in DIALOGS)
    for name, (crop, width) in WEB.items():
        target = boxes[name].get("highlight")
        frames = []
        if target:
            frames.append((target["x"], target["y"], target["x"] + target["w"], target["y"] + target["h"]))
        jobs[name] = (os.path.join(args.web, f"{name}.png"), crop, frames, [], width, name in DIALOGS)

    os.makedirs(OUT, exist_ok=True)
    problems = 0
    for name, job in jobs.items():
        output = os.path.join(OUT, f"{name}.webp")
        image = build(*job)
        if args.check:
            if not os.path.exists(output):
                print(f"missing {output}")
                problems += 1
            elif Image.open(output).size != image.size:
                print(f"differs {output}")
                problems += 1
            continue
        image.save(output, "WEBP", quality=80, method=6)
        print(f"{name}.webp  {image.width} x {image.height}  {os.path.getsize(output) // 1024} KB")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
