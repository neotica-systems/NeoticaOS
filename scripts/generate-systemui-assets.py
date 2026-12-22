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


def make_qs_icons(fw_dir, size=24):
    """Generate crisp 8x-supersampled white monochrome icons for the notification shade quick toggles."""
    ss = 8
    S = size * ss
    FG = (248, 249, 255, 255)
    CLR = (0, 0, 0, 0)
    cx = cy = S / 2.0

    def new_canvas():
        im = Image.new("RGBA", (S, S), CLR)
        return im, ImageDraw.Draw(im)

    def save_icon(im, name):
        out = im.resize((size, size), Image.LANCZOS)
        p = os.path.join(fw_dir, name)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        out.save(p, optimize=True)

    # 1. Wi-Fi: 3 concentric upward arcs + bottom dot
    im, dr = new_canvas()
    by = S * 0.78
    dot_r = S * 0.085
    dr.ellipse([cx - dot_r, by - dot_r, cx + dot_r, by + dot_r], fill=FG)
    sw = max(2, int(round(S * 0.085)))
    for rad in (S * 0.25, S * 0.42, S * 0.59):
        dr.arc([cx - rad, by - rad, cx + rad, by + rad], start=225, end=315, fill=FG, width=sw)
    save_icon(im, "neotica_ic_qs_wifi.png")

    # 2. Sound (normal): speaker cone + 2 sound waves
    im, dr = new_canvas()
    dr.polygon([
        (S * 0.14, S * 0.39), (S * 0.31, S * 0.39),
        (S * 0.50, S * 0.22), (S * 0.50, S * 0.78),
        (S * 0.31, S * 0.61), (S * 0.14, S * 0.61),
    ], fill=FG)
    wsw = max(2, int(round(S * 0.075)))
    for rad in (S * 0.17, S * 0.31):
        dr.arc([S * 0.52 - rad, cy - rad, S * 0.52 + rad, cy + rad], start=310, end=50, fill=FG, width=wsw)
    save_icon(im, "neotica_ic_qs_sound.png")

    # 3. Vibrate: upright phone + vibration bars on left & right
    im, dr = new_canvas()
    px0, py0, px1, py1 = S * 0.34, S * 0.20, S * 0.66, S * 0.80
    dr.rounded_rectangle([px0, py0, px1, py1], radius=S * 0.06, outline=FG, width=max(2, int(round(S * 0.075))))
    vsw = max(2, int(round(S * 0.065)))
    dr.line([(S * 0.23, S * 0.30), (S * 0.23, S * 0.70)], fill=FG, width=vsw)
    dr.line([(S * 0.13, S * 0.38), (S * 0.13, S * 0.62)], fill=FG, width=vsw)
    dr.line([(S * 0.77, S * 0.30), (S * 0.77, S * 0.70)], fill=FG, width=vsw)
    dr.line([(S * 0.87, S * 0.38), (S * 0.87, S * 0.62)], fill=FG, width=vsw)
    save_icon(im, "neotica_ic_qs_vibrate.png")

    # 4. Silent: speaker cone + X / diagonal slash
    im, dr = new_canvas()
    dr.polygon([
        (S * 0.14, S * 0.39), (S * 0.31, S * 0.39),
        (S * 0.50, S * 0.22), (S * 0.50, S * 0.78),
        (S * 0.31, S * 0.61), (S * 0.14, S * 0.61),
    ], fill=FG)
    xsw = max(2, int(round(S * 0.08)))
    dr.line([(S * 0.61, S * 0.38), (S * 0.85, S * 0.62)], fill=FG, width=xsw)
    dr.line([(S * 0.85, S * 0.38), (S * 0.61, S * 0.62)], fill=FG, width=xsw)
    save_icon(im, "neotica_ic_qs_silent.png")

    # 5. Brightness: sun disc + 8 rays
    im, dr = new_canvas()
    sr = S * 0.19
    dr.ellipse([cx - sr, cy - sr, cx + sr, cy + sr], fill=FG)
    rsw = max(2, int(round(S * 0.08)))
    for i in range(8):
        ang = i * math.pi / 4.0
        x0 = cx + S * 0.28 * math.cos(ang)
        y0 = cy + S * 0.28 * math.sin(ang)
        x1 = cx + S * 0.41 * math.cos(ang)
        y1 = cy + S * 0.41 * math.sin(ang)
        dr.line([(x0, y0), (x1, y1)], fill=FG, width=rsw)
    save_icon(im, "neotica_ic_qs_brightness.png")

    # 6. Auto-Rotation: two opposing curved arrows
    im, dr = new_canvas()
    rr = S * 0.33
    rsw = max(2, int(round(S * 0.085)))
    dr.arc([cx - rr, cy - rr, cx + rr, cy + rr], start=210, end=350, fill=FG, width=rsw)
    dr.arc([cx - rr, cy - rr, cx + rr, cy + rr], start=30, end=170, fill=FG, width=rsw)
    # Arrowheads at ~350 deg (right-top) and ~170 deg (left-bottom)
    dr.polygon([(S * 0.84, S * 0.46), (S * 0.68, S * 0.34), (S * 0.88, S * 0.26)], fill=FG)
    dr.polygon([(S * 0.16, S * 0.54), (S * 0.32, S * 0.66), (S * 0.12, S * 0.74)], fill=FG)
    save_icon(im, "neotica_ic_qs_rotation.png")

    # 7. Settings gear (clean 8-tooth gear for shade header)
    im, dr = new_canvas()
    pts = []
    teeth = 8
    r_out, r_in = S * 0.42, S * 0.30
    for i in range(teeth * 2):
        a0 = (i * math.pi / teeth) - 0.14
        a1 = (i * math.pi / teeth) + 0.14
        r = r_out if i % 2 == 0 else r_in
        pts.append((cx + r * math.cos(a0), cy + r * math.sin(a0)))
        pts.append((cx + r * math.cos(a1), cy + r * math.sin(a1)))
    dr.polygon(pts, fill=FG)
    hr = S * 0.15
    dr.ellipse([cx - hr, cy - hr, cx + hr, cy + hr], fill=CLR)
    save_icon(im, "neotica_ic_qs_settings.png")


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

    # --- quick toggles icons (notification shade)
    make_qs_icons(D(fw))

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
