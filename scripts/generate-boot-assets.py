#!/usr/bin/env python3
"""
Generates power-of-two OpenGL ES 1.0 boot animation textures for NeoticaOS
from the canonical assets under assets/branding/.

All generated textures follow AOSP 1.6 (libagl) power-of-two constraints:
  - neotica-boot-emblem.png       (128x128 RGBA)
  - neotica-boot-ring-mask.png    (128x128 RGBA)
  - neotica-boot-ring-shine.png   (256x128 RGB)
  - android-logo-mask.png         (256x64  RGBA)
  - android-logo-shine.png        (512x64  RGB)
  - neotica-boot-loader-mask.png  (128x16  RGBA)
  - neotica-boot-loader-shine.png (256x16  RGB)
  - neotica-boot-footer.png       (256x32  RGBA)

Usage:
  ./scripts/generate-boot-assets.py [target] [--preview /tmp/boot-preview.png]
"""
import argparse
import math
import os
import sys
from PIL import Image, ImageDraw, ImageFont

# Canonical Neotica brand palette
INDIGO_DARK = (36, 33, 74)       # #24214a
INDIGO_BASE = (41, 38, 83)       # #292653
PERIWINKLE_MID = (109, 126, 194) # #6d7ec2
PERIWINKLE = (120, 138, 204)     # #788acc
PERIWINKLE_HI = (164, 182, 255)  # #a4b6ff
WHITE_TINT = (248, 249, 255)     # #f8f9ff


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def lerp_rgb(c0, c1, t: float):
    t = max(0.0, min(1.0, t))
    return (
        int(round(lerp(c0[0], c1[0], t))),
        int(round(lerp(c0[1], c1[1], t))),
        int(round(lerp(c0[2], c1[2], t))),
    )


def sample_gradient(stops, u: float):
    """Sample a cyclic [0, 1) multi-stop RGB gradient."""
    u = u % 1.0
    for i in range(len(stops) - 1):
        p0, c0 = stops[i]
        p1, c1 = stops[i + 1]
        if p0 <= u <= p1:
            span = max(1e-6, p1 - p0)
            # Smoothstep for silky light transitions
            t = (u - p0) / span
            t = t * t * (3.0 - 2.0 * t)
            return lerp_rgb(c0, c1, t)
    return stops[-1][1]


def make_emblem(branding_dir: str) -> Image.Image:
    src = Image.open(os.path.join(branding_dir, "neoticaos-emblem.png")).convert("RGBA")
    resized = src.resize((92, 92), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    canvas.paste(resized, ((128 - 92) // 2, (128 - 92) // 2), resized)
    return canvas


def make_ring_mask() -> Image.Image:
    # 4x supersampled rounded-square outline cutout around the 92x92 emblem
    scale = 4
    w, h = 128 * scale, 128 * scale
    alpha = Image.new("L", (w, h), 255)
    draw = ImageDraw.Draw(alpha)

    # Outer ring boundary (108x108 centered -> 10..118)
    draw.rounded_rectangle(
        [10 * scale, 10 * scale, 118 * scale - 1, 118 * scale - 1],
        radius=28 * scale,
        fill=0,
    )
    # Refill inner area opaque black (102x102 centered -> 13..115) leaving a 3px crisp halo ring
    draw.rounded_rectangle(
        [13 * scale, 13 * scale, 115 * scale - 1, 115 * scale - 1],
        radius=25 * scale,
        fill=255,
    )

    alpha_ds = alpha.resize((128, 128), Image.Resampling.LANCZOS)
    mask = Image.new("RGBA", (128, 128), (0, 0, 0, 255))
    mask.putalpha(alpha_ds)
    return mask


def make_diagonal_shine(w: int, h: int, slope: float, stops) -> Image.Image:
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        for x in range(w):
            u = ((x + y * slope) % w) / float(w)
            px[x, y] = sample_gradient(stops, u)
    return img


def make_wordmark_mask(branding_dir: str) -> Image.Image:
    src = Image.open(os.path.join(branding_dir, "neoticaos-wordmark.png")).convert("RGBA")
    # Preserve exact 271:44 aspect ratio -> 224x36 centered inside 256x64
    target_w = 224
    target_h = int(round(src.height * (target_w / float(src.width))))
    resized = src.resize((target_w, target_h), Image.Resampling.LANCZOS)

    wordmark_canvas = Image.new("RGBA", (256, 64), (0, 0, 0, 0))
    wordmark_canvas.paste(resized, ((256 - target_w) // 2, (64 - target_h) // 2), resized)

    # Invert alpha: opaque black background, transparent letters for shine sweep
    _, _, _, a = wordmark_canvas.split()
    inv_a = a.point(lambda v: 255 - v)
    mask = Image.new("RGBA", (256, 64), (0, 0, 0, 255))
    mask.putalpha(inv_a)
    return mask


def make_loader_mask() -> Image.Image:
    # 5 rounded pill slots centered inside 128x16
    scale = 4
    w, h = 128 * scale, 16 * scale
    alpha = Image.new("L", (w, h), 255)
    draw = ImageDraw.Draw(alpha)

    pill_w = 18
    pill_h = 6
    gap = 6
    count = 5
    total_w = count * pill_w + (count - 1) * gap  # 114px
    start_x = (128 - total_w) // 2                # 7px
    y0 = (16 - pill_h) // 2                       # 5px

    for i in range(count):
        x0 = start_x + i * (pill_w + gap)
        draw.rounded_rectangle(
            [x0 * scale, y0 * scale, (x0 + pill_w) * scale - 1, (y0 + pill_h) * scale - 1],
            radius=3 * scale,
            fill=0,
        )

    alpha_ds = alpha.resize((128, 16), Image.Resampling.LANCZOS)
    mask = Image.new("RGBA", (128, 16), (0, 0, 0, 255))
    mask.putalpha(alpha_ds)
    return mask


def load_sans_font(size: int):
    candidates = [
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
        "/usr/share/fonts/truetype/freefont/FreeSansBold.ttf",
    ]
    for path in candidates:
        if os.path.isfile(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def make_footer(branding_dir: str) -> Image.Image:
    # Subtle Neotica Systems emblem + tracked uppercase label in 256x32 RGBA
    scale = 2
    cw, ch = 256 * scale, 32 * scale
    canvas = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)

    emblem_src = Image.open(os.path.join(branding_dir, "neotica-systems-emblem.png")).convert("RGBA")
    emblem_sz = 16 * scale
    emblem = emblem_src.resize((emblem_sz, emblem_sz), Image.Resampling.LANCZOS)

    font = load_sans_font(9 * scale)
    label = "N E O T I C A   S Y S T E M S"
    bbox = draw.textbbox((0, 0), label, font=font)
    text_w = bbox[2] - bbox[0]
    text_h = bbox[3] - bbox[1]

    gap = 7 * scale
    total_w = emblem_sz + gap + text_w
    x0 = (cw - total_w) // 2

    canvas.paste(emblem, (x0, (ch - emblem_sz) // 2), emblem)
    text_x = x0 + emblem_sz + gap - bbox[0]
    text_y = (ch - text_h) // 2 - bbox[1]
    draw.text((text_x, text_y), label, font=font, fill=(130, 146, 208, 225))

    return canvas.resize((256, 32), Image.Resampling.LANCZOS)


def render_preview(assets: dict, preview_path: str):
    """Render a 4-frame 320x480 contact sheet simulating BootAnimation.cpp."""
    mw, mh = 320, 480
    frames = []
    times = [0.0, 0.45, 0.9, 1.35]

    def draw_tex(screen: Image.Image, tex: Image.Image, x: int, gl_y: int, clip_box=None):
        # Convert OpenGL bottom-left y to PIL top-left y
        top_y = mh - gl_y - tex.height
        if clip_box is None:
            if tex.mode == "RGBA":
                screen.paste(tex, (x, top_y), tex)
            else:
                screen.paste(tex, (x, top_y))
        else:
            cx0, cy0, cx1, cy1 = clip_box
            region = Image.new("RGBA", (cx1 - cx0, cy1 - cy0), (0, 0, 0, 0))
            region.paste(tex.convert("RGBA"), (x - cx0, top_y - cy0))
            screen.paste(region, (cx0, cy0), region)

    for elapsed in times:
        screen = Image.new("RGB", (mw, mh), (0, 0, 0))
        bob = int(round(2.0 * math.sin(elapsed * 2.2)))

        # 1. Emblem + orbiting ring
        emblem_w, emblem_h = assets["neotica-boot-emblem.png"].size
        ex = (mw - emblem_w) // 2
        ey = (mh // 2) + 26 + bob
        e_clip = (ex, mh - ey - emblem_h, ex + emblem_w, mh - ey)
        rshine = assets["neotica-boot-ring-shine.png"]
        rt = (elapsed / 2.6) % 1.0
        roff = int((1.0 - rt) * rshine.width)
        rx = ex - roff
        draw_tex(screen, rshine, rx, ey, e_clip)
        draw_tex(screen, rshine, rx + rshine.width, ey, e_clip)
        draw_tex(screen, assets["neotica-boot-ring-mask.png"], ex, ey)
        draw_tex(screen, assets["neotica-boot-emblem.png"], ex, ey)

        # 2. Wordmark + shine
        wm = assets["android-logo-mask.png"]
        ws = assets["android-logo-shine.png"]
        wx = (mw - wm.width) // 2
        wy = (mh // 2) - 48
        w_clip = (wx, mh - wy - wm.height, wx + wm.width, mh - wy)
        wt = (elapsed / 2.2) % 1.0
        woff = int((1.0 - wt) * ws.width)
        wsx = wx - woff
        draw_tex(screen, ws, wsx, wy, w_clip)
        draw_tex(screen, ws, wsx + ws.width, wy, w_clip)
        draw_tex(screen, wm, wx, wy)

        # 3. 5-pill wave loader
        lm = assets["neotica-boot-loader-mask.png"]
        ls = assets["neotica-boot-loader-shine.png"]
        lx = (mw - lm.width) // 2
        ly = (mh // 2) - 76
        l_clip = (lx, mh - ly - lm.height, lx + lm.width, mh - ly)
        lt = (elapsed / 1.3) % 1.0
        loff = int((1.0 - lt) * ls.width)
        lsx = lx - loff
        draw_tex(screen, ls, lsx, ly, l_clip)
        draw_tex(screen, ls, lsx + ls.width, ly, l_clip)
        draw_tex(screen, lm, lx, ly)

        # 4. Neotica Systems footer
        ft = assets["neotica-boot-footer.png"]
        fx = (mw - ft.width) // 2
        fy = 24
        draw_tex(screen, ft, fx, fy)

        frames.append(screen)

    pad = 12
    sheet = Image.new("RGB", (len(frames) * mw + (len(frames) + 1) * pad, mh + 2 * pad), (24, 24, 32))
    for i, fr in enumerate(frames):
        sheet.paste(fr, (pad + i * (mw + pad), pad))
    sheet.save(preview_path, "PNG")
    print(f"Saved preview contact sheet: {preview_path}")


def main() -> int:
    ap = argparse.ArgumentParser(description="Generate NeoticaOS boot animation PNG assets")
    ap.add_argument("target", nargs="?", default="donut-1.6", help="Target directory name (default: donut-1.6)")
    ap.add_argument("--preview", default="", help="Optional path to render a 4-frame 320x480 preview PNG")
    args = ap.parse_args()

    root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    branding_dir = os.path.join(root, "assets", "branding")
    out_dir = os.path.join(
        root, "targets", args.target, "overlay",
        "frameworks", "base", "core", "res", "assets", "images",
    )
    os.makedirs(out_dir, exist_ok=True)

    ring_stops = [
        (0.00, INDIGO_BASE),
        (0.32, INDIGO_BASE),
        (0.44, PERIWINKLE),
        (0.50, WHITE_TINT),
        (0.56, PERIWINKLE_HI),
        (0.68, INDIGO_BASE),
        (1.00, INDIGO_BASE),
    ]
    wordmark_stops = [
        (0.00, PERIWINKLE_MID),
        (0.36, PERIWINKLE_MID),
        (0.45, PERIWINKLE_HI),
        (0.50, WHITE_TINT),
        (0.55, PERIWINKLE_HI),
        (0.64, PERIWINKLE_MID),
        (1.00, PERIWINKLE_MID),
    ]
    loader_stops = [
        (0.00, INDIGO_DARK),
        (0.30, INDIGO_DARK),
        (0.43, PERIWINKLE),
        (0.50, WHITE_TINT),
        (0.57, PERIWINKLE_HI),
        (0.70, INDIGO_DARK),
        (1.00, INDIGO_DARK),
    ]

    assets = {
        "neotica-boot-emblem.png": make_emblem(branding_dir),
        "neotica-boot-ring-mask.png": make_ring_mask(),
        "neotica-boot-ring-shine.png": make_diagonal_shine(256, 128, 0.75, ring_stops),
        "android-logo-mask.png": make_wordmark_mask(branding_dir),
        "android-logo-shine.png": make_diagonal_shine(512, 64, 0.65, wordmark_stops),
        "neotica-boot-loader-mask.png": make_loader_mask(),
        "neotica-boot-loader-shine.png": make_diagonal_shine(256, 16, 0.0, loader_stops),
        "neotica-boot-footer.png": make_footer(branding_dir),
    }

    for name, img in assets.items():
        path = os.path.join(out_dir, name)
        img.save(path, "PNG", optimize=True)
        w, h = img.size
        assert (w & (w - 1)) == 0 and (h & (h - 1)) == 0, f"Non-POT texture {name}: {w}x{h}"
        print(f"  {name:30s} {w:3d}x{h:<3d} {img.mode:4s} ({os.path.getsize(path):,} B)")

    if args.preview:
        render_preview(assets, args.preview)

    return 0


if __name__ == "__main__":
    sys.exit(main())
