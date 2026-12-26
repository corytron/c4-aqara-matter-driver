#!/usr/bin/env python3
"""Draw the Composer icons of both drivers as crisp low-poly figures (docs/design.md section 5.8).

    tools/make_icons.py                 write the four PNGs under src/*/www/images/
    tools/make_icons.py --check         write nothing; exit 1 when a committed file differs from the drawing
    tools/make_icons.py --preview DIR   write only a sheet of them, also large, on dark, white and grey under DIR

Run by hand, only when the art changes; the PNGs are committed, and CI does not run this. It needs numpy, torch and
Pillow and takes its turn on the GPU through the maintainer's private gpu-toolkit (GPU_TOOLKIT, default
~/projects/gpu-toolkit):

    ~/projects/gpu-toolkit/.venv/bin/python tools/make_icons.py

The look is that of the author's other drivers (c4-awolvision-driver docs/icons-design.md, rules R21 to R29): few
flat facets, one colour each, mirrored left and right, a soft light from the upper left, no grain and no gradient.
Each size is built and drawn on its own, never scaled from another one. The models are numbers in this file, read off
published sizes; no picture is traced or used.

The bridge: a square hub, 105 mm wide with round corners, a dark top, a glossy black band and a warm grey base. The
Matter mark lies on its top, from its geometry: one arm turned three times about its centre.

The sensor: the FP400, a round white puck 64 mm across, seen a little from the left, with the notch at its top, the
small badge on its front and the darker base behind it.
"""

import argparse
import math
import os
import sys

sys.path.insert(0, os.environ.get("GPU_TOOLKIT", os.path.expanduser("~/projects/gpu-toolkit")))

import numpy as np  # noqa: E402
from gpu_toolkit import gpu, render  # noqa: E402
from PIL import Image, ImageChops  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZES = {16: "sm", 32: "lg"}
SUPERSAMPLES = 32
FIRM = 1.35  # the pair's edge, a little harder than its coverage, so that it is crisp at 1x

# Each material is a ramp between two colours; a facet's light picks its place on it.
RAMPS = {
    "top": ("#24272c", "#6d737d"),
    "band": ("#0c0e11", "#3a3f47"),
    "base": ("#4b4844", "#a39d95"),
    "white": ("#7d8590", "#fbfcfd"),
    "rim": ("#626a75", "#cfd5dc"),
    "back": ("#565c66", "#a9afb8"),
}
FIXED = {"mark": "#f4f7fa", "led": "#7fd0ff", "badge": "#7a828d", "notch": "#aab1bb", "notch_rim": "#7f8792"}
SHADE = {"base": 0.06, "key": 0.92, "fill": 0.14, "sky": 0.04}


def unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


FILL, SKY = unit((0.95, 0.30, -0.05)), np.array([0.0, 1.0, 0.0])


def mixed(material, t):
    if material in FIXED:
        return FIXED[material]
    low, high = (np.array([int(c[i : i + 2], 16) for i in (1, 3, 5)], float) for c in RAMPS[material])
    return "#{:02x}{:02x}{:02x}".format(*(round(v) for v in low + (high - low) * min(1.0, max(0.0, t))))


class Figure:
    """Convex bodies and flat marks on them, painted in the order they are added. World: x right, y up, z to the
    viewer; the camera turns the figure by YAW and then tips it by PITCH."""

    def __init__(self, yaw, pitch, key):
        a, b = math.radians(yaw), math.radians(pitch)
        turn = np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]])
        tip = np.array([[1, 0, 0], [0, math.cos(b), -math.sin(b)], [0, math.sin(b), math.cos(b)]])
        self.camera, self.key, self.polygons = tip @ turn, unit(key), []

    def body(self, faces):
        """faces: (points, material, the way it faces for the light or None for its own)."""
        middle = np.mean([np.mean(p, 0) for p, _, _ in faces], 0)
        seen = []
        for points, material, lean in faces:
            points = np.asarray(points, float)
            normal = np.cross(points[1] - points[0], points[2] - points[0])
            if normal @ (points.mean(0) - middle) < 0:
                normal = -normal
            flat = points @ self.camera.T
            if (self.camera @ normal)[2] > 1e-9:
                seen.append((flat[:, 2].mean(), flat, material, self.camera @ unit(normal if lean is None else lean)))
        for _, flat, material, n in sorted(seen, key=lambda f: f[0]):
            light = SHADE["base"] + SHADE["key"] * max(0.0, n @ self.key) + SHADE["fill"] * max(0.0, n @ FILL)
            self.polygons.append((flat[:, :2], mixed(material, light + SHADE["sky"] * max(0.0, n @ SKY))))

    def mark(self, points, material):
        self.polygons.append(((np.asarray(points, float) @ self.camera.T)[:, :2], FIXED[material]))

    def draw(self, size, device, fill=0.985, lift=0.0):
        """The figure as wide as FILL of the picture, or as high, in its middle; LIFT moves it up."""
        everything = np.vstack([p for p, _ in self.polygons])
        low, high = everything.min(0), everything.max(0)
        side, centre = max(high - low) / fill, (low + high) / 2
        x, y = centre[0] - side / 2, -centre[1] - side / 2 + lift * side
        scene = {
            "viewBox": [x, y, side, side],
            "polygons": [{"points": (p * (1, -1)).tolist(), "color": c} for p, c in self.polygons],
        }
        samples = SUPERSAMPLES if size <= 64 else 16
        out = render.render(scene, size, samples, device).astype(float)
        if size <= 32:
            out[..., 3] = ((out[..., 3] / 255 - 0.5) * FIRM + 0.5).clip(0, 1) * 255
        out[out[..., 3] < 1] = 0
        return Image.fromarray((out + 0.5).astype(np.uint8), "RGBA")


# The Matter mark, in a box of 256 x 251: an arm with its tip at (128, 0), and the centre of the three.
CENTRE = np.array((128.0, 147.8))
INNER, OUTER, HALF, SHOULDER = 82.5, 112.4, 14.82, 8.556
INNER_END, OUTER_END = math.atan2(51.98, 64.29), math.atan2(79.03, 79.86)


def matter_mark(steps):
    """The three arms as polygons round the mark's centre: each a stem and a piece of a ring."""
    end = math.sqrt(OUTER**2 - HALF**2)
    stem = [(0, 0), (HALF, SHOULDER), (HALF, end), (-HALF, end), (-HALF, SHOULDER)]
    outer = [OUTER_END * (2 * i / steps - 1) for i in range(steps + 1)]
    inner = [INNER_END * (1 - 2 * i / steps) for i in range(steps + 1)]
    ring = [(OUTER * math.sin(a), OUTER * math.cos(a)) for a in outer]
    ring += [(INNER * math.sin(a), INNER * math.cos(a)) for a in inner]
    for k in range(3):
        c, s = math.cos(k * math.tau / 3), math.sin(k * math.tau / 3)
        for piece in (stem, ring):
            yield np.array([(u * c - (v - CENTRE[1]) * s, u * s + (v - CENTRE[1]) * c) for u, v in piece])


def square(half, corner, steps):
    """A square with round corners, from the middle of its front, mirrored about x = 0."""
    out = []
    for turn, (cx, cz) in enumerate(((1, 1), (1, -1), (-1, -1), (-1, 1))):
        for i in range(steps + 1):
            a = math.radians(90 - 90 * turn - 90 * i / steps)
            out.append(((half - corner) * cx + corner * math.cos(a), (half - corner) * cz + corner * math.sin(a)))
    return np.array(out)


def at(plan, y):
    return np.column_stack([plan[:, 0], np.full(len(plan), y), plan[:, 1]])


def wall(low, high, material):
    n = len(low)
    return [([low[i], low[(i + 1) % n], high[(i + 1) % n], high[i]], material, None) for i in range(n)]


def hub(size):
    small, tiny = size <= 32, size <= 16
    fig = Figure(0, 52 if tiny else 48 if small else 44, (-0.60, 0.76, 0.18))
    half, corner, steps = 52.5, 25.0, 2 if small else 3
    high = 40.0 if small else 34.0
    foot, seam = at(square(half - 3, corner - 2, steps), 0), at(square(half, corner, steps), high * 0.62)
    edge = at(square(half, corner, steps), high - 1.5)
    rim = at(square(half - (1.5 if small else 2.5), corner - 1, steps), high)
    fig.body(wall(foot, seam, "base") + [(foot, "base", None)] + [(seam, "base", None)])
    faces = wall(seam, edge, "band")
    # The top: a fan of facets that lean outwards a little, for the light alone; the plane itself is flat.
    middle, n = np.array([0.0, high, 0.0]), len(rim)
    faces += [([edge[i], edge[(i + 1) % n], rim[(i + 1) % n], rim[i]], "top", (0, 1, 0.55)) for i in range(n)]
    for i in range(n):
        a, b = rim[i], rim[(i + 1) % n]
        lean = unit((a + b) / 2 - middle) * 0.34
        faces.append(([middle, a, b], "top", (lean[0], 1.0, lean[2])))
    fig.body(faces)
    scale = (0.355 if tiny else 0.335 if small else 0.30) if small else 0.27
    for piece in matter_mark(4 if small else 8):
        if tiny:  # sub-pixel strokes vanish: the arms a little fatter
            c = piece.mean(0)
            piece = c + (piece - c) * 1.10
        fig.mark([(u * scale, high, v * scale - (0 if small else 2)) for u, v in piece], "mark")
    if not small:
        fig.mark([(1.3 * math.cos(a), high, 41 + 1.3 * math.sin(a)) for a in np.arange(8) * math.tau / 8], "led")
    return fig


def ring(radius, z, n):
    a = math.pi / 2 + (np.arange(n) + 0.5) * math.tau / n
    return np.column_stack([radius * np.cos(a), radius * np.sin(a), np.full(n, z)])


def sensor(size):
    small, tiny = size <= 32, size <= 16
    n = 10 if tiny else 12 if small else 16
    fig = Figure(-31, 9, (-0.42, 0.66, 0.62))
    back, base = ring(27.5, -21, n), ring(27.5, -9, n)
    fig.body(wall(back, base, "back") + [(back, "back", None), (base, "back", None)])
    # The puck, from behind to its front: a chamfer, the side, a chamfer, and a face of facets in two rows. Its rim
    # is darker than the face: white on Composer's white would have no edge.
    rear, low, high = ring(28, -10.5, n), ring(32, -6.5, n), ring(32, 4.0, n)
    lip, face, middle = ring(29.0, 9.0, n), ring(16.0, 10.5, n), np.array([0.0, 0.0, 10.5])
    faces = wall(rear, low, "rim") + wall(low, high, "rim") + wall(high, lip, "rim") + [(rear, "white", None)]
    for i in range(n):
        j = (i + 1) % n
        out = unit((lip[i] + lip[j]) / 2 * (1, 1, 0))
        faces.append(([lip[i], lip[j], face[j], face[i]], "white", out * 0.30 + (0, 0, 1)))
        faces.append(([middle, face[i], face[j]], "white", out * 0.13 + (0, 0, 1)))
    fig.body(faces)
    bold = 1.5 if tiny else 1.25 if small else 1.0

    def shape(points, z=10.6):
        return [(x, y, z) for x, y in points]

    def notch(w):
        return [(-w, 28.4), (-w, 21.5), (-w * 0.55, 18.6 - (w - 4)), (w * 0.55, 18.6 - (w - 4)), (w, 21.5), (w, 28.4)]

    if not tiny:
        fig.mark(shape(notch(4.2 * bold + 1.0), 9.6), "notch_rim")
    fig.mark(shape(notch(4.2 * bold), 9.7), "notch_rim" if tiny else "notch")
    w, h = 5.2 * bold, 2.3 * bold
    fig.mark(shape([(-w, -5), (-w + h, -5 + h), (w - h, -5 + h), (w, -5), (w - h, -5 - h), (-w + h, -5 - h)]), "badge")
    return fig


DRAWN = {("aqara_matter", "aqara_matter"): hub, ("aqara_presence", "aqara_fp400"): sensor}


def sheet(pictures):
    out = Image.new("RGBA", (1420, 3 * 300), "#ffffff")
    for row, ground in enumerate(("#181e2c", "#ffffff", "#f0f0f0")):
        out.paste(ground, (0, 300 * row, out.width, 300 * row + 300))
        for i, pair in enumerate(pictures):
            x = 20 + 700 * i
            for im, factor in ((pair[256], 1), (pair[32], 6), (pair[16], 8), (pair[32], 1), (pair[16], 1)):
                big = im.resize((im.width * factor, im.height * factor), Image.Resampling.NEAREST)
                out.alpha_composite(big, (x, 20 + 300 * row))
                x += big.width + 14
    return out


def main():
    args = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    args.add_argument("--check", action="store_true")
    args.add_argument("--preview", metavar="DIR")
    args = args.parse_args()
    device = str(gpu.acquire(2000)).split(":")[0]
    wrong, pictures = 0, []
    for (tree, name), figure in DRAWN.items():
        pair = {size: figure(size).draw(size, device) for size in SIZES}
        if args.preview:
            pair[256] = figure(256).draw(256, device)
            pictures.append(pair)
            continue
        for size, im in pair.items():
            path = os.path.join(ROOT, "src", tree, "www", "images", "devices_" + SIZES[size], f"{name}_{size}.png")
            if args.check:
                old = Image.open(path).convert("RGBA") if os.path.exists(path) else None
                # A step of 2 of 255 between the card and the processor is no difference.
                if not old or max(hi for _, hi in ImageChops.difference(old, im).getextrema()) > 2:
                    print("differs:", os.path.relpath(path, ROOT))
                    wrong = 1
            else:
                os.makedirs(os.path.dirname(path), exist_ok=True)
                im.save(path, optimize=True)
                print(os.path.relpath(path, ROOT))
    if args.preview:
        os.makedirs(args.preview, exist_ok=True)
        sheet(pictures).save(os.path.join(args.preview, "icons.png"))
    return wrong


if __name__ == "__main__":
    sys.exit(main())
