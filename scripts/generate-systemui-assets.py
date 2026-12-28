#!/usr/bin/env python3
"""
Recolors stock AOSP PNG and 9-patch drawables into NeoticaOS's palette for
a given target (`donut-1.6` or `froyo-2.2`) while preserving 9-patch 1px
stretch/padding control borders.

Shared brand/UI assets (NeoticaUnlockSlider, NeoticaQuickToggles, monochrome
QS icons, lockscreen emblem/wordmark, Browser/Settings icons, wallpaper, and
boot animation textures) live in neotica-systems/NeoticaUI.

Usage:
    python3 scripts/generate-systemui-assets.py --aosp /path/to/pristine-aosp donut-1.6
    python3 scripts/generate-systemui-assets.py --aosp /path/to/pristine-aosp froyo-2.2

Requires Pillow (`pip install pillow`).
"""

import argparse
import colorsys
import os
import sys
from PIL import Image

INDIGO_DEEP = (27, 24, 56)       # #1b1838
INDIGO_DARK = (36, 33, 74)       # #24214a
INDIGO_BASE = (41, 38, 83)       # #292653
INDIGO_LIFT = (58, 54, 115)      # #3a3673
INDIGO_HI = (75, 71, 147)        # #4b4793
PERIWINKLE = (120, 138, 204)     # #788acc
PERIWINKLE_HI = (164, 182, 255)  # #a4b6ff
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


def vgradient(top, bottom, hairline_bottom=None, hairline_top=None):
    def fn(x, y, w, h, px, a):
        t = y / max(1, h - 1)
        c = lerp(top, bottom, t)
        if hairline_bottom is not None and y >= h - 2:
            return hairline_bottom
        if hairline_top is not None and y <= 1:
            return hairline_top
        return c
    return fn


def to_periwinkle(x, y, w, h, px, a):
    hh, ss, vv = colorsys.rgb_to_hsv(px[0] / 255.0, px[1] / 255.0, px[2] / 255.0)
    if ss > 0.35 and 0.18 < hh < 0.45:  # stock green ring -> periwinkle
        r, g, b = colorsys.hsv_to_rgb(0.64, 0.50, max(vv, 0.85))
        return (int(r * 255), int(g * 255), int(b * 255))
    return px


def recolor_framework_dir(S, D, fw_rel, statusbar_is_9patch=False):
    bar = vgradient((246, 247, 255), (205, 212, 240), hairline_bottom=PERIWINKLE)
    sb_name = "statusbar_background.9.png" if statusbar_is_9patch else "statusbar_background.png"
    recolor(S(fw_rel + "/" + sb_name), D(fw_rel + "/" + sb_name), bar, nine_patch=statusbar_is_9patch)

    # Notification shade
    recolor(S(fw_rel + "/status_bar_background.png"), D(fw_rel + "/status_bar_background.png"),
            lambda x, y, w, h, px, a: (228, 232, 247))
    recolor(S(fw_rel + "/status_bar_header_background.9.png"), D(fw_rel + "/status_bar_header_background.9.png"),
            vgradient(INDIGO_LIFT, INDIGO_DARK, hairline_bottom=PERIWINKLE), nine_patch=True)
    recolor(S(fw_rel + "/title_bar_portrait.9.png"), D(fw_rel + "/title_bar_portrait.9.png"),
            vgradient(INDIGO_HI, INDIGO_BASE, hairline_top=PERIWINKLE), nine_patch=True)
    recolor(S(fw_rel + "/status_bar_close_on.9.png"), D(fw_rel + "/status_bar_close_on.9.png"),
            duotone(INDIGO_DARK, PERIWINKLE_HI, lo=0.35, hi=0.95), nine_patch=True)

    item = duotone((120, 136, 204), (246, 247, 255), lo=0.45, hi=0.96)
    for name in ("status_bar_item_background_normal", "status_bar_item_background_pressed",
                 "status_bar_item_background_focus", "status_bar_item_app_background_normal"):
        recolor(S(fw_rel + "/" + name + ".9.png"), D(fw_rel + "/" + name + ".9.png"), item, nine_patch=True)

    # Pattern unlock cells (indigo cells, periwinkle active ring, red error stays stock)
    for name in ("indicator_code_lock_point_area_green", "indicator_code_lock_drag_direction_green_up"):
        recolor(S(fw_rel + "/" + name + ".png"), D(fw_rel + "/" + name + ".png"), to_periwinkle)
    recolor(S(fw_rel + "/indicator_code_lock_point_area_default.png"),
            D(fw_rel + "/indicator_code_lock_point_area_default.png"),
            duotone((20, 18, 44), (62, 58, 118), lo=0.0, hi=0.30))


def recolor_search_widget(S, D, pkg_rel, field_prefix):
    recolor(S(pkg_rel + "/search_floater.9.png"), D(pkg_rel + "/search_floater.9.png"),
            duotone(INDIGO_DARK, INDIGO_LIFT, lo=0.80, hi=1.0), nine_patch=True)
    field = {
        "default": (INDIGO_DEEP, PERIWINKLE),
        "pressed": (INDIGO_BASE, PERIWINKLE_HI),
        "selected": (INDIGO_DARK, PERIWINKLE_HI),
    }
    for state, (fill, border) in field.items():
        def mapper(x, y, w, h, px, a, fill=fill, border=border):
            t = (0.97 - lum(px)) / 0.22
            return lerp(fill, border, t)
        recolor(S("%s/%s_%s.9.png" % (pkg_rel, field_prefix, state)),
                D("%s/%s_%s.9.png" % (pkg_rel, field_prefix, state)),
                mapper, nine_patch=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--aosp", required=True, help="pristine upstream AOSP source tree")
    ap.add_argument("target", nargs="?", default="donut-1.6", choices=["donut-1.6", "froyo-2.2"])
    args = ap.parse_args()

    root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    overlay = os.path.join(root, "targets", args.target, "overlay")
    aosp = args.aosp

    def S(rel):
        p = os.path.join(aosp, rel)
        if not os.path.isfile(p):
            sys.exit("ERROR: missing stock asset %s" % p)
        return p

    def D(rel):
        return os.path.join(overlay, rel)

    if args.target == "donut-1.6":
        recolor_framework_dir(S, D, "frameworks/base/core/res/res/drawable", statusbar_is_9patch=False)
        bar = vgradient((246, 247, 255), (205, 212, 240), hairline_bottom=PERIWINKLE)
        recolor(S("frameworks/base/core/res/res/drawable-land/statusbar_background.png"),
                D("frameworks/base/core/res/res/drawable-land/statusbar_background.png"), bar)
        recolor_search_widget(S, D, "packages/apps/Launcher/res/drawable", "textfield_searchwidget")
    elif args.target == "froyo-2.2":
        for density in ("mdpi", "hdpi"):
            recolor_framework_dir(S, D, "frameworks/base/core/res/res/drawable-" + density,
                                  statusbar_is_9patch=True)
            recolor_search_widget(S, D, "packages/apps/QuickSearchBox/res/drawable-" + density,
                                  "textfield_search_empty")
            recolor_search_widget(S, D, "packages/apps/QuickSearchBox/res/drawable-" + density,
                                  "textfield_search")

    print("NeoticaOS %s stock-recolored SystemUI assets written to %s" % (args.target, overlay))


if __name__ == "__main__":
    main()
