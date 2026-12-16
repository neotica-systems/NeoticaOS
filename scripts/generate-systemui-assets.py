#!/usr/bin/env python3
"""
Generates the NeoticaOS Donut (AOSP 1.6) SystemUI bitmap overlays from the stock
AOSP art, so the 9-patch metadata, sizes and alpha shapes of the stock assets are
preserved while the colors follow the NeoticaOS brand palette.

Inputs : a PRISTINE android-1.6_r2 source tree (stock PNGs must not have been
         overwritten by the overlay yet) + assets/branding/*.png
Outputs: targets/<target>/overlay/<aosp-relative-path>

Generated assets
  frameworks/base/core/res/res/drawable{,-land}/statusbar_background.png
  frameworks/base/core/res/res/drawable/status_bar_background.png
  frameworks/base/core/res/res/drawable/status_bar_header_background.9.png
  frameworks/base/core/res/res/drawable/title_bar_portrait.9.png
  frameworks/base/core/res/res/drawable/status_bar_close_on.9.png
  frameworks/base/core/res/res/drawable/status_bar_item_*_normal/pressed/focus.9.png
  frameworks/base/core/res/res/drawable/neotica_lock_emblem.png
  frameworks/base/core/res/res/drawable/neotica_lock_wordmark.png
  packages/apps/Launcher/res/drawable/search_floater.9.png
  packages/apps/Launcher/res/drawable/textfield_searchwidget_*.9.png
  packages/apps/Browser/res/drawable/ic_launcher_browser.png   (48x48)
  packages/apps/Settings/res/drawable/ic_launcher_settings.png (48x48)

Usage:
  ./scripts/generate-systemui-assets.py --aosp /path/to/pristine/aosp [target]
"""
import argparse
import math
import colorsys
import os
import sys
from PIL import Image, ImageDraw

# Canonical Neotica brand palette (same as generate-boot-assets.py)
INDIGO_DEEP = (27, 24, 56)       # #1b1838
INDIGO_DARK = (36, 33, 74)       # #24214a
INDIGO_BASE = (41, 38, 83)       # #292653
INDIGO_LIFT = (58, 54, 115)      # #3a3673
INDIGO_HI = (75, 71, 147)        # #4b4793
PERIWINKLE = (120, 138, 204)     # #788acc
PERIWINKLE_HI = (164, 182, 255)  # #a4b6ff
LAVENDER = (200, 212, 255)       # #c8d4ff
WHITE_TINT = (248, 249, 255)     # #f8f9ff


def lerp(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def lum(px):
    return (0.299 * px[0] + 0.587 * px[1] + 0.114 * px[2]) / 255.0


def recolor(src_path, dst_path, mapper, nine_patch=False):
    """Recolors every pixel via mapper(x, y, w, h, (r,g,b), alpha) -> (r,g,b)
    keeping the alpha channel. For 9-patch files the 1px control border is kept
    byte-for-byte so stretch/padding metadata survives."""
    im = Image.open(src_path).convert("RGBA")
    w, h = im.size
    src = im.load()
    out = Image.new("RGBA", (w, h))
    dst = out.load()
    for y in range(h):
        for x in range(w):
            r, g, b, a = src[x, y]
            if nine_patch and (x == 0 or y == 0 or x == w - 1 or y == h - 1):
                dst[x, y] = (r, g, b, a)
                continue
            if a == 0:
                dst[x, y] = (r, g, b, 0)
                continue
            nr, ng, nb = mapper(x, y, w, h, (r, g, b), a)
            dst[x, y] = (nr, ng, nb, a)
    os.makedirs(os.path.dirname(dst_path), exist_ok=True)
    out.save(dst_path, optimize=True)


def duotone(dark, light, lo=0.0, hi=1.0):
    def fn(x, y, w, h, px, a):
        t = (lum(px) - lo) / max(1e-6, hi - lo)
        return lerp(dark, light, t)
    return fn


def vgradient(top, bottom, hairline_bottom=None, hairline_top=None, inner_h=None):
    def fn(x, y, w, h, px, a):
        t = y / max(1, h - 1)
        c = lerp(top, bottom, t)
        if hairline_bottom is not None and y >= h - 2:
            return hairline_bottom
        if hairline_top is not None and y <= 1:
            return hairline_top
        return c
    return fn


# --------------------------------------------------------------------------- icons

def rounded_plate(size, ss=8):
    """Neotica indigo rounded-square plate with a periwinkle hairline (48x48 launcher icons)."""
    n = size * ss
    plate = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(plate)
    m = int(2 * ss)
    r = int(11 * ss)
    # vertical gradient fill clipped to a rounded rect
    grad = Image.new("RGBA", (n, n))
    gp = grad.load()
    for yy in range(n):
        c = lerp(INDIGO_LIFT, INDIGO_DARK, yy / (n - 1))
        for xx in range(n):
            gp[xx, yy] = (c[0], c[1], c[2], 255)
    mask = Image.new("L", (n, n), 0)
    ImageDraw.Draw(mask).rounded_rectangle([m, m, n - m - 1, n - m - 1], radius=r, fill=255)
    plate.paste(grad, (0, 0), mask)
    d.rounded_rectangle([m, m, n - m - 1, n - m - 1], radius=r,
                        outline=PERIWINKLE + (255,), width=int(1.6 * ss))
    # soft top highlight
    hl = Image.new("L", (n, n), 0)
    ImageDraw.Draw(hl).rounded_rectangle([m + ss, m + ss, n - m - ss - 1, n // 2], radius=r - ss, fill=26)
    plate.paste(Image.new("RGBA", (n, n), WHITE_TINT + (255,)), (0, 0), hl)
    return plate


def make_browser_icon(path, size=48):
    ss = 8
    n = size * ss
    img = rounded_plate(size, ss)
    d = ImageDraw.Draw(img)
    cx = cy = n / 2
    rad = 14.5 * ss
    stroke = int(2.2 * ss)
    col = WHITE_TINT + (255,)
    acc = PERIWINKLE_HI + (255,)
    d.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], outline=col, width=stroke)
    # meridian ellipses
    d.ellipse([cx - rad * 0.48, cy - rad, cx + rad * 0.48, cy + rad], outline=acc, width=int(1.7 * ss))
    # vertical axis + equator + two latitudes
    d.line([cx, cy - rad, cx, cy + rad], fill=acc, width=int(1.7 * ss))
    d.line([cx - rad, cy, cx + rad, cy], fill=acc, width=int(1.7 * ss))
    for lat in (-0.5, 0.5):
        yy = cy + rad * lat
        half = math.sqrt(max(0.0, 1 - lat * lat)) * rad
        d.line([cx - half, yy, cx + half, yy], fill=acc, width=int(1.4 * ss))
    img = img.resize((size, size), Image.Resampling.LANCZOS)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, optimize=True)


def make_settings_icon(path, size=48):
    ss = 8
    n = size * ss
    img = rounded_plate(size, ss)
    cx = cy = n / 2
    teeth = 8
    r_out = 15.5 * ss
    r_root = 11.5 * ss
    pts = []
    for i in range(teeth):
        a0 = 2 * math.pi * i / teeth
        step = 2 * math.pi / teeth
        # tooth: flat top spanning ~40% of pitch, root gap on the rest
        for (frac, rad) in ((-0.30, r_root), (-0.17, r_out), (0.17, r_out), (0.30, r_root)):
            a = a0 + frac * step
            pts.append((cx + rad * math.cos(a), cy + rad * math.sin(a)))
    gear = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    gd = ImageDraw.Draw(gear)
    gd.polygon(pts, fill=WHITE_TINT + (255,))
    gd.ellipse([cx - 6.2 * ss, cy - 6.2 * ss, cx + 6.2 * ss, cy + 6.2 * ss], fill=(0, 0, 0, 0))
    img.alpha_composite(gear)
    d = ImageDraw.Draw(img)
    d.ellipse([cx - 3.2 * ss, cy - 3.2 * ss, cx + 3.2 * ss, cy + 3.2 * ss], fill=PERIWINKLE_HI + (255,))
    img = img.resize((size, size), Image.Resampling.LANCZOS)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, optimize=True)


def make_lock_emblem(branding_dir, path, size=64):
    emb = Image.open(os.path.join(branding_dir, "neoticaos-emblem.png")).convert("RGBA")
    emb = emb.resize((size, size), Image.Resampling.LANCZOS)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    emb.save(path, optimize=True)


def make_lock_wordmark(branding_dir, path, height=30):
    wm = Image.open(os.path.join(branding_dir, "neoticaos-wordmark.png")).convert("RGBA")
    w, h = wm.size
    wm = wm.resize((max(1, int(round(w * height / h))), height), Image.Resampling.LANCZOS)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    wm.save(path, optimize=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--aosp", required=True, help="pristine android-1.6_r2 source tree")
    ap.add_argument("target", nargs="?", default="donut-1.6")
    args = ap.parse_args()

    root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    overlay = os.path.join(root, "targets", args.target, "overlay")
    branding = os.path.join(root, "assets", "branding")
    aosp = args.aosp

    def S(rel):  # stock source
        p = os.path.join(aosp, rel)
        if not os.path.isfile(p):
            sys.exit("ERROR: missing stock asset %s" % p)
        return p

    def D(rel):  # overlay destination
        return os.path.join(overlay, rel)

    fw = "frameworks/base/core/res/res/drawable"

    # --- collapsed status bar: Neotica-tinted light bar (stock stat_sys icons are dark glyphs
    #     designed for a light bar, so the bar stays light but takes the brand tint + hairline)
    bar = vgradient((246, 247, 255), (205, 212, 240), hairline_bottom=PERIWINKLE)
    recolor(S(fw + "/statusbar_background.png"), D(fw + "/statusbar_background.png"), bar)
    recolor(S("frameworks/base/core/res/res/drawable-land/statusbar_background.png"),
            D("frameworks/base/core/res/res/drawable-land/statusbar_background.png"), bar)

    # --- notification shade
    recolor(S(fw + "/status_bar_background.png"), D(fw + "/status_bar_background.png"),
            lambda x, y, w, h, px, a: (228, 232, 247))
    recolor(S(fw + "/status_bar_header_background.9.png"), D(fw + "/status_bar_header_background.9.png"),
            vgradient(INDIGO_LIFT, INDIGO_DARK, hairline_bottom=PERIWINKLE), nine_patch=True)
    recolor(S(fw + "/title_bar_portrait.9.png"), D(fw + "/title_bar_portrait.9.png"),
            vgradient(INDIGO_HI, INDIGO_BASE, hairline_top=PERIWINKLE), nine_patch=True)
    recolor(S(fw + "/status_bar_close_on.9.png"), D(fw + "/status_bar_close_on.9.png"),
            duotone(INDIGO_DARK, PERIWINKLE_HI, lo=0.35, hi=0.95), nine_patch=True)
    item = duotone((120, 136, 204), (246, 247, 255), lo=0.45, hi=0.96)
    for name in ("status_bar_item_background_normal", "status_bar_item_background_pressed",
                 "status_bar_item_background_focus", "status_bar_item_app_background_normal"):
        recolor(S(fw + "/" + name + ".9.png"), D(fw + "/" + name + ".9.png"), item, nine_patch=True)

    # --- lockscreen brand assets
    make_lock_emblem(branding, D(fw + "/neotica_lock_emblem.png"))
    make_lock_wordmark(branding, D(fw + "/neotica_lock_wordmark.png"))

    # --- pattern unlock: indigo cells, periwinkle (instead of green) success/drag ring;
    #     the red error ring stays red.
    def to_periwinkle(x, y, w, h, px, a):
        hh, ss, vv = colorsys.rgb_to_hsv(px[0] / 255.0, px[1] / 255.0, px[2] / 255.0)
        if ss > 0.35 and 0.18 < hh < 0.45:          # the green ring
            r, g, b = colorsys.hsv_to_rgb(0.64, 0.50, max(vv, 0.85))
            return (int(r * 255), int(g * 255), int(b * 255))
        return px
    for name in ("indicator_code_lock_point_area_green", "indicator_code_lock_drag_direction_green_up"):
        recolor(S(fw + "/" + name + ".png"), D(fw + "/" + name + ".png"), to_periwinkle)
    recolor(S(fw + "/indicator_code_lock_point_area_default.png"),
            D(fw + "/indicator_code_lock_point_area_default.png"),
            duotone((20, 18, 44), (62, 58, 118), lo=0.0, hi=0.30))

    # --- Launcher: device-only search widget
    la = "packages/apps/Launcher/res/drawable"
    recolor(S(la + "/search_floater.9.png"), D(la + "/search_floater.9.png"),
            duotone(INDIGO_DARK, INDIGO_LIFT, lo=0.80, hi=1.0), nine_patch=True)
    field = {
        "default": (INDIGO_DEEP, PERIWINKLE),
        "pressed": (INDIGO_BASE, PERIWINKLE_HI),
        "selected": (INDIGO_DARK, PERIWINKLE_HI),
    }
    for state, (fill, border) in field.items():
        def mapper(x, y, w, h, px, a, fill=fill, border=border):
            t = (0.97 - lum(px)) / 0.22  # light fill -> 0 (fill), grey/orange rim -> 1 (border)
            return lerp(fill, border, t)
        recolor(S(la + "/textfield_searchwidget_%s.9.png" % state),
                D(la + "/textfield_searchwidget_%s.9.png" % state), mapper, nine_patch=True)

    # --- Browser + Settings launcher icons (all other AOSP icons stay stock)
    make_browser_icon(D("packages/apps/Browser/res/drawable/ic_launcher_browser.png"))
    make_settings_icon(D("packages/apps/Settings/res/drawable/ic_launcher_settings.png"))

    print("NeoticaOS SystemUI assets written to %s" % overlay)


if __name__ == "__main__":
    main()
