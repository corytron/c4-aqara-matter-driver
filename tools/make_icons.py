#!/usr/bin/env python3
"""Draw the Composer icons of both drivers (docs/design.md section 5.8).

    tools/make_icons.py                 write the PNGs under src/*/www/images/
    tools/make_icons.py --check         write nothing; exit 1 when a committed file differs from the drawing
    tools/make_icons.py --preview DIR   also write a large one of each and a sheet on light and dark under DIR

Run by hand, only when the art changes; the PNGs are committed, and CI does not run this. It needs torch and
Pillow and takes its turn on the GPU through the maintainer's private gpu-toolkit (GPU_TOOLKIT, default
~/projects/gpu-toolkit):

    ~/projects/gpu-toolkit/.venv/bin/python tools/make_icons.py

Each size is drawn on its own, supersampled, never scaled from another one.

The bridge: the Matter mark. One arm turned three times about its centre, all from straight lines and two arcs
round the arm's tip; no file of anybody's is used.

The sensor: the FP400, 64 mm across, as signed distances that rays are marched into: the round front part with
soft edges, the base behind it, seen a little from the left. The notch and the badge are colours on the front.
At 16 px they are drawn larger than they are, or they would vanish. While somebody is there the notch, the
window of the sensor's light, is blue.
"""

import argparse
import math
import os
import sys

sys.path.insert(0, os.environ.get("GPU_TOOLKIT", os.path.expanduser("~/projects/gpu-toolkit")))

import torch  # noqa: E402
from gpu_toolkit import gpu  # noqa: E402
from PIL import Image, ImageChops  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZES = {16: "sm", 32: "lg"}

# The Matter mark, in a box of 256 x 251: an arm with its tip at (128, 0), and the centre of the three.
CENTRE = (128.0, 147.8)
INNER, OUTER, HALF, SHOULDER, END = 82.5, 112.4, 14.82, 8.556, (79.03, 79.86)
INK = (0.047, 0.071, 0.129)

# The FP400, in mm; z points out of its front.
RADIUS, THICK, SOFT = 32.0, 21.0, 6.5
BLUE = (0.44, 0.69, 0.93)
BASE_RADIUS, BASE_FROM, BASE_TO = 27.5, -21.0, -12.0
TURN, TILT = math.radians(-33), math.radians(7)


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


def matter(size, dev):
    ss = 32 if size <= 64 else 6
    x, y = grid(size, ss, dev)
    span = 256 * 16 / 15.6 if size <= 32 else 280  # nearly edge to edge: every pixel counts
    x, y = (x - 0.5) * span + 128, (y - 0.5) * span + 125.1
    inside = torch.zeros_like(x, dtype=torch.bool)
    for k in range(3):
        c, s = math.cos(k * math.tau / 3), math.sin(k * math.tau / 3)
        dx, dy = x - CENTRE[0], y - CENTRE[1]
        u, v = (c * dx - s * dy).abs(), s * dx + c * dy + CENTRE[1]
        r = torch.hypot(u, v)
        # The stem down to the ring, its tip a flat roof; the ring's piece, cut off at both ends.
        stem = (u < HALF) & (v > u * SHOULDER / HALF) & (r < OUTER)
        slope = END[1] - 64.29, END[0] - 51.98  # the cut, from (51.98, 64.29) to END
        cut = (v - 64.29) * slope[1] - (u - 51.98) * slope[0] > 0
        inside |= stem | ((r > INNER) & (r < OUTER) & (v > 0) & cut)
    one = torch.ones_like(x)
    return pixels([one * c for c in INK], inside.float(), size, ss)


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


def occupied(size, dev):
    return fp400(size, dev, lit=True)


def fp400(size, dev, lit=False):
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
    light = sum(n * k for n, k in zip(normal, key, strict=False)).clamp(min=0)
    face = normal[2].clamp(min=0) ** 3
    tone = 0.52 + 0.32 * light + 0.24 * face
    base = p[2] < -THICK / 2 + 0.3
    tone = torch.where(base, 0.40 + 0.18 * light, tone)
    front = ~base & (p[2] > -THICK / 2 + 1)
    notch = torch.maximum(pill(p[0], (p[1] - 24.0).clamp(max=0), 4.2 * bold, 4.2 * bold), 14 - p[1])
    rim = 0.6 * bold
    window = front & (notch < 0)
    if not lit:
        tone = torch.where(window, tone * 0.88, tone)
    tone = torch.where(front & (notch.abs() < rim), tone * 0.74, tone)
    badge = pill(p[0], p[1] + 5.0, 5.0 * bold, 2.3 * bold)
    tone = torch.where(front & (normal[2] > 0.9) & (badge < 0), tone * 0.58, tone)
    # White on Composer's white: the outline a little darker.
    view = turned((zero, zero, zero + 1))
    edge = 1 - sum(n * v for n, v in zip(normal, view, strict=False)).clamp(0, 1)
    tone = tone * (1 - 0.42 * edge**3)
    rgb = [tone * c for c in (1.0, 0.997, 0.985)]
    if lit:
        rgb = [torch.where(window, c * tone, v) for c, v in zip(BLUE, rgb, strict=True)]
    # A soft shadow down and to the left, as on a wall.
    away = torch.hypot(x + 6.5, (y + 4.5) * 1.02) - 27.5
    shade = 0.30 * (1 - (away / 7).clamp(0, 1)) ** 2
    alpha = torch.where(hit, torch.ones_like(x), shade)
    rgb = [torch.where(hit, c, torch.zeros_like(c)) for c in rgb]
    return pixels(rgb, alpha, size, ss)


DRAWN = {
    ("aqara_matter", "aqara_matter"): matter,
    ("aqara_presence", "aqara_fp400"): fp400,
    ("aqara_presence", "aqara_fp400_occupied"): occupied,
}


def sheet(pictures):
    out = Image.new("RGBA", (590 * len(pictures), 560), "#ffffff")
    out.paste("#2b2b2b", (0, 280, 590 * len(pictures), 560))
    for row in range(2):
        for i, pair in enumerate(pictures):
            x = 20 + 590 * i
            for im, factor in ((pair[256], 1), (pair[32], 5), (pair[16], 5), (pair[32], 1), (pair[16], 1)):
                big = im.resize((im.width * factor, im.height * factor), Image.Resampling.NEAREST)
                out.alpha_composite(big, (x, 12 + 280 * row))
                x += big.width + 14 if factor > 1 or im.width == 256 else 0
                if factor == 1 and im.width == 32:
                    x += 40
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
            pair[256] = draw(256, dev)
            pictures.append(pair)
    if args.preview:
        os.makedirs(args.preview, exist_ok=True)
        sheet(pictures).save(os.path.join(args.preview, "icons.png"))
    return wrong


if __name__ == "__main__":
    sys.exit(main())
