#!/usr/bin/env python3
"""Draw the Composer icons of both drivers (docs/design.md section 5.8).

    tools/make_icons.py                 write the four PNGs under src/*/www/images/
    tools/make_icons.py --check         write nothing; exit 1 when a committed file differs from the drawing
    tools/make_icons.py --preview DIR   write only a sheet of them, also large, on dark, white and grey under DIR

Run by hand, only when the art changes; the PNGs are committed, and CI does not run this. It needs numpy, torch and
Pillow and takes its turn on the GPU through the maintainer's private gpu-toolkit (GPU_TOOLKIT, default
~/projects/gpu-toolkit):

    ~/projects/gpu-toolkit/.venv/bin/python tools/make_icons.py

Each size is drawn on its own, never scaled from another one. The models are numbers in this file, read off published
sizes; no picture is traced or used.

The bridge: a square hub, 105 mm wide with round corners, a dark top, a glossy black band and a warm grey base, in the
low-poly look of the author's other drivers (c4-awolvision-driver docs/icons-design.md, rules R21 to R29): few flat
facets, one colour each, mirrored left and right, a soft light from the upper left, no grain and no gradient. The
Matter mark lies on its top, from its geometry: one arm turned three times about its centre.

The sensor: the FP400, 64 mm across, as signed distances that rays are marched into: the round front part with soft
edges, the base behind it, seen a little from the left. The badge is a colour on the front; the notch at the top is the
window of its light, and it is lit. At 16 px both are drawn larger than they are, or they would vanish.
"""

import argparse
import math
import os
import sys

sys.path.insert(0, os.environ.get("GPU_TOOLKIT", os.path.expanduser("~/projects/gpu-toolkit")))

import numpy as np  # noqa: E402
import torch  # noqa: E402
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
}
FIXED = {"mark": "#f4f7fa", "led": "#7fd0ff"}
SHADE = {"base": 0.06, "key": 0.92, "fill": 0.14, "sky": 0.04}


# The FP400, in mm; z points out of its front. Its light: the colours of a thin film, and what it throws around.
RADIUS, THICK, SOFT = 32.0, 21.0, 6.5
BASE_RADIUS, BASE_FROM, BASE_TO = 27.5, -21.0, -12.0
TURN, TILT = math.radians(-33), math.radians(7)
CYAN, BLUE, VIOLET, GLOW = (0.16, 0.84, 1.0), (0.13, 0.50, 1.0), (0.50, 0.36, 1.0), (0.40, 0.74, 1.0)
HALO = (-2.0, 30.5)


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


def grid(size, ss, dev):
    at = (torch.arange(size * ss, device=dev, dtype=torch.float32) + 0.5) / (size * ss)
    y, x = torch.meshgrid(at, at, indexing="ij")
    return x, y


def pixels(rgb, alpha, size, ss):
    """Samples to an RGBA image: averaged with premultiplied alpha."""

    def mean(v):
        return v.reshape(size, ss, size, ss).mean((1, 3))

    a = mean(alpha)
    out = [mean(c * alpha) / a.clamp(min=1e-6) for c in rgb]
    full = torch.stack([*out, a], -1).clamp(0, 1)
    full[a < 1 / 512] = 0
    return Image.fromarray((full * 255 + 0.5).to(torch.uint8).cpu().numpy(), "RGBA")


def disc(p, radius, low, high, soft):
    """Signed distance to a round slab from z = low to high with rounded edges."""
    half = (high - low) / 2
    r = torch.hypot(p[0], p[1]) - radius + soft
    z = (p[2] - (low + high) / 2).abs() - half + soft
    return torch.hypot(r.clamp(min=0), z.clamp(min=0)) + torch.maximum(r, z).clamp(max=0) - soft


def scene(p):
    return torch.minimum(disc(p, RADIUS, -THICK / 2, THICK / 2, SOFT), disc(p, BASE_RADIUS, BASE_FROM, BASE_TO, 1.0))


def pill(x, y, half_width, radius):
    return torch.hypot((x.abs() - half_width + radius).clamp(min=0), y) - radius


def lamp(rgb, p, notch, front, bold):
    """The window of the sensor's light, lit: nearly white inside, cyan to violet towards its edge, and its glow on
    the white around it. It shines by itself: no light or shade falls on it."""
    window = front & (notch < 0)
    across = ((p[0] / (4.2 * bold) - (p[1] - 23) / 9) / 3 + 0.5).clamp(0, 1)
    left, right = (across * 2).clamp(0, 1), (across * 2 - 1).clamp(0, 1)
    core = 0.62 * torch.exp(-((p[0] / (2.0 * bold)) ** 2) - ((p[1] - 22.5) / 4.0) ** 2)
    glow = 0.62 * torch.exp(-notch.clamp(min=0) / (3.4 * bold)) * front
    out = []
    for c, cyan, blue, violet, g in zip(rgb, CYAN, BLUE, VIOLET, GLOW, strict=True):
        film = cyan + (blue - cyan) * left + (violet - blue) * right
        out.append(torch.where(window, film + (1 - film) * core, c + (g * c.clamp(max=1) - c) * glow))
    return out


def fp400(size, dev):
    ss = 24 if size <= 64 else 4
    bold = 1.55 if size == 16 else 1.25 if size == 32 else 1.0
    x, y = grid(size, ss, dev)
    x, y = (x - 0.5) * 69 - 3.1, (0.5 - y) * 69 - 0.4
    ca, sa, cb, sb = math.cos(TURN), math.sin(TURN), math.cos(TILT), math.sin(TILT)

    def turned(v):  # from the picture to the sensor
        a, b, c = v
        b, c = cb * b - sb * c, sb * b + cb * c
        return ca * a + sa * c, b, -sa * a + ca * c

    zero = torch.zeros_like(x)
    origin, ray = turned((x, y, zero + 80)), turned((zero, zero, zero - 1))
    t = zero.clone()
    for _ in range(90):
        t = t + scene([o + t * d for o, d in zip(origin, ray, strict=False)]).clamp(max=20) * 0.95
    p = [o + t * d for o, d in zip(origin, ray, strict=False)]
    hit = scene(p) < 0.05
    e = 0.02
    normal = []
    for i in range(3):
        q = [c + (e if k == i else 0) for k, c in enumerate(p)]
        w = [c - (e if k == i else 0) for k, c in enumerate(p)]
        normal.append((scene(q) - scene(w)) / (2 * e))
    key = turned((-0.25 * torch.ones_like(x), 0.62 * torch.ones_like(x), 0.74 * torch.ones_like(x)))
    lit = sum(n * k for n, k in zip(normal, key, strict=False)).clamp(min=0)
    face = normal[2].clamp(min=0) ** 3
    tone = 0.52 + 0.32 * lit + 0.24 * face
    base = p[2] < -THICK / 2 + 0.3
    tone = torch.where(base, 0.40 + 0.18 * lit, tone)
    front = ~base & (p[2] > -THICK / 2 + 1)
    notch = torch.maximum(pill(p[0], (p[1] - 24.0).clamp(max=0), 4.2 * bold, 4.2 * bold), 14 - p[1])
    badge = pill(p[0], p[1] + 5.0, 5.0 * bold, 2.3 * bold)
    tone = torch.where(front & (normal[2] > 0.9) & (badge < 0), tone * 0.58, tone)
    # White on Composer's white: the outline a little darker.
    view = turned((zero, zero, zero + 1))
    edge = 1 - sum(n * v for n, v in zip(normal, view, strict=False)).clamp(0, 1)
    tone = tone * (1 - 0.42 * edge**3)
    rgb = [tone * c for c in (1.0, 0.997, 0.985)]
    rgb = lamp(rgb, p, notch, front, bold)
    # A soft shadow down and to the left, as on a wall.
    away = torch.hypot(x + 6.5, (y + 4.5) * 1.02) - 27.5
    shade = 0.30 * (1 - (away / 7).clamp(0, 1)) ** 2
    # The light also hangs in the air just above the window.
    halo = 0.50 * torch.exp(-(((x - HALO[0]) / 7.5) ** 2) - ((y - HALO[1]) / 2.4) ** 2)
    alpha = torch.where(hit, torch.ones_like(x), torch.maximum(shade, halo))
    rgb = [torch.where(hit, c, g * (halo > shade)) for c, g in zip(rgb, GLOW, strict=True)]
    return pixels(rgb, alpha, size, ss)


def bridge(size, dev):
    return hub(size).draw(size, str(dev).split(":")[0])


DRAWN = {("aqara_matter", "aqara_matter"): bridge, ("aqara_presence", "aqara_fp400"): fp400}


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
    dev = gpu.acquire(3000)
    wrong, pictures = 0, []
    for (tree, name), draw in DRAWN.items():
        pair = {size: draw(size, dev) for size in SIZES}
        if args.preview:
            pair[256] = draw(256, dev)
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
