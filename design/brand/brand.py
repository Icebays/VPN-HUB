#!/usr/bin/env python3
"""The VPN-HUB logo: one drawing, every file.

Run it after changing the drawing: python3 design/brand/brand.py
Needs shapely and pillow.

The letters stand on a grid of stripes, so every horizontal of a letter is
exactly one stripe. The dash is one stripe too: it runs into the H and is
its bar. The icon is the V with the dash running out of its right edge.
Small sizes use five stripes, large ones seven.
"""
import io
import re
import struct
import sys
from pathlib import Path

from PIL import Image, ImageColor, ImageDraw, ImageFilter
from shapely import affinity
from shapely.geometry import Point, Polygon, box
from shapely.ops import unary_union

ROOT = Path(__file__).resolve().parents[2]
FL = ROOT / "clients/flutter"

# (ground, letters, dash)
LIGHT = ("#FFFFFF", "#0F2466", "#2F62F0")
DARK = ("#000000", "#FFFFFF", "#5E8DFF")
SKEW = -13
STEM = 25


# --- drawing -------------------------------------------------------------


class Grid:
    def __init__(self, n):
        gap = 0.27 if n > 5 else 0.3
        self.n, self.mid = n, n // 2
        self.pitch = 100 / (n - gap)
        self.stripe = self.pitch * (1 - gap)

    def edge(self, i):
        """The middle of the gap above stripe i."""
        return self.pitch * i - (self.pitch - self.stripe) / 2

    def cut(self, g):
        x0, _, x1, _ = g.bounds
        return [g.intersection(box(x0 - 1, i * self.pitch, x1 + 1, i * self.pitch + self.stripe)) for i in range(self.n)]


def rbox(x0, y0, x1, y1, tl=0, tr=0, br=0, bl=0):
    g = box(x0, y0, x1, y1)
    for cx, cy, r, qx, qy in ((x0 + tl, y0 + tl, tl, x0, y0), (x1 - tr, y0 + tr, tr, x1, y0), (x1 - br, y1 - br, br, x1, y1), (x0 + bl, y1 - bl, bl, x0, y1)):
        if r:
            corner = box(min(cx, qx), min(cy, qy), max(cx, qx), max(cy, qy))
            g = g.difference(corner.difference(Point(cx, cy).buffer(r, quad_segs=8)))
    return g


def letter(c, g):
    """The letter, 100 high, and its width."""
    s, e, m, n = STEM, g.edge, g.mid, g.n
    if c == "V":
        w, foot = 80, 24
        return Polygon([(0, 0), (28, 0), (w / 2, 100 - s * 1.35), (w - 28, 0), (w, 0), (w / 2 + foot / 2, 100), (w / 2 - foot / 2, 100)]), w
    if c == "H":
        w = 74
        return unary_union([box(0, 0, s, 100), box(w - s, 0, w, 100), box(1, e(m), w - 1, e(m + 1))]), w
    if c == "N":
        w = 78
        return unary_union([box(0, 0, s, 100), box(w - s, 0, w, 100), Polygon([(0, 0), (29, 0), (w, 100), (w - 29, 100)])]), w
    if c == "U":
        w = 74
        return rbox(0, 0, w, 100, br=30, bl=30).difference(rbox(s, -1, w - s, e(n - 1), br=9, bl=9)), w
    if c == "P":
        w = 70
        return unary_union([box(0, 0, s, 100), rbox(0, 0, w, e(m + 1), tr=27, br=27).difference(rbox(s, e(1), w - s, e(m), tr=9, br=9))]), w
    if c == "B":
        w = 74
        top = rbox(0, 0, w - 4, e(m + 1), tr=26, br=20).difference(rbox(s, e(1), w - 4 - s, e(m), tr=9, br=9))
        low = rbox(0, e(m), w, 100, tr=20, br=28).difference(rbox(s, e(m + 1), w - s, e(n - 1), tr=9, br=9))
        return unary_union([box(0, 0, s, 100), top, low]), w
    raise ValueError(c)


def lean(g):
    return affinity.skew(g, xs=SKEW, origin=(0, 50))


def place(rows, dash):
    """Move the drawing to the origin."""
    x0, y0, x1, y1 = unary_union(rows + [dash]).bounds
    f = lambda g: affinity.translate(g, -x0, -y0)
    return [f(r) for r in rows], f(dash), (x1 - x0, y1 - y0), x0


def wordmark(n):
    """Rows of all the letters, the dash, the size, and the rows without the V."""
    g = Grid(n)
    x, letters, hyphen, bar = 0, [], 0, 0
    for c in "VPN-HUB":
        if c == "-":
            hyphen = x + 1
            x += 43
            continue
        shape, w = letter(c, g)
        if c == "P":
            x -= 9
        letters.append(affinity.translate(shape, x, 0))
        if c == "H":
            bar = x + w - STEM
        x += w + 9
    y = g.mid * g.pitch
    dash = box(hyphen, y, bar, y + g.stripe)
    clear = box(hyphen, y - 0.1, bar + 0.01, y + g.stripe + 0.1)
    rows, rest = ([lean(r.difference(clear)) for r in g.cut(unary_union(ls))] for ls in (letters, letters[1:]))
    rows, dash, size, x0 = place(rows, lean(dash))
    return rows, dash, size, [affinity.translate(r, -x0, 0) for r in rest]


def mark(n):
    """The V, 100 high, its top left at the origin; the dash is 1000 long."""
    g = Grid(n)
    v, w = letter("V", g)
    y = g.mid * g.pitch
    rows, dash = [lean(r) for r in g.cut(v)], lean(box(w - 6, y, w + 1000, y + g.stripe))
    x0 = unary_union(rows).bounds[0]
    return [affinity.translate(r, -x0, 0) for r in rows], affinity.translate(dash, -x0, 0)


# --- output --------------------------------------------------------------


def num(v):
    s = f"{v:.1f}"
    return s[:-2] if s.endswith(".0") else s


def polys(g):
    return [p for p in getattr(g, "geoms", [g]) if p.geom_type == "Polygon" and p.area > 0.01]


def d(*gs):
    o = ""
    for g in gs:
        for p in polys(g):
            assert not p.interiors
            o += "M" + " ".join(f"{num(x)} {num(y)}" for x, y in list(p.exterior.coords)[:-1]) + "Z"
    return o


def data(rows):
    """Rows as text for the apps: '/' between rows, ';' between pieces."""
    return "/".join(";".join(" ".join(f"{num(x)} {num(y)}" for x, y in list(p.exterior.coords)[:-1]) for p in polys(r)) for r in rows)


def superellipse(size, n=5):
    import math

    pts = []
    for i in range(360):
        t = math.radians(i)
        c, s = math.cos(t), math.sin(t)
        pts.append((size / 2 * (1 + math.copysign(abs(c) ** (2 / n), c)), size / 2 * (1 + math.copysign(abs(s) ** (2 / n), s))))
    return Polygon(pts)


# The V in a 100 × 100 icon: its height and where it stands.
V_H, V_X = 74, 11


def icon(theme, n=7, shape="full", v=V_H, x=V_X, mono=False):
    """The icon as layers (shape, colour) in a 100 x 100 box. shape: full
    (square), tile (rounded), none (no ground)."""
    ground, ink, line = theme
    if mono:
        ink = line = "#FFFFFF"
    rows, dash = mark(n)
    k = v / 100
    f = lambda g: affinity.translate(affinity.scale(g, k, k, origin=(0, 0)), x, (100 - v) / 2)
    tile = box(0, 0, 100, 100) if shape != "tile" else superellipse(100)
    return ([] if shape == "none" else [(tile, ground)]) + [(f(r), ink) for r in rows] + [(f(dash).intersection(tile), line)]


def svg(layers):
    b = ""
    for color in dict.fromkeys(c for _, c in layers):
        b += f'<path d="{d(*[g for g, c in layers if c == color])}" fill="{color}"/>'
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">{b}</svg>'


def png(layers, px):
    """Drawn larger, then scaled down: even stripes at small sizes."""
    big = max(1, min(8, 8192 // px)) * px
    out = None
    for g, color in layers:
        a = Image.new("L", (big, big))
        dr = ImageDraw.Draw(a)
        for p in polys(g):
            dr.polygon([(x * big / 100, y * big / 100) for x, y in p.exterior.coords], fill=255)
            for h in p.interiors:
                dr.polygon([(x * big / 100, y * big / 100) for x, y in h.coords], fill=0)
        a = a.resize((px, px), Image.BOX)
        rgba = ImageColor.getrgb(color)
        if len(rgba) == 4:
            a = a.point(lambda v: v * rgba[3] // 255)
        if out is None:
            out = Image.new("RGBA", (px, px), rgba[:3] + (0,))
        layer = Image.new("RGBA", (px, px), rgba[:3] + (255,))
        layer.putalpha(a)
        out.alpha_composite(layer)
    return out


def save(path, img, opaque=False):
    path.parent.mkdir(parents=True, exist_ok=True)
    (img.convert("RGB") if opaque else img).save(path, optimize=True)


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def replace(path, pattern, new):
    t = path.read_text()
    t2, n = re.subn(pattern, lambda _: new, t, flags=re.S)
    if not n:
        sys.exit(f"{path}: nothing matches {pattern}")
    path.write_text(t2)


def desktop(px):
    """Mac and Windows: a rounded tile with a thin edge, so that white stands
    out on white. Mac also leaves the margin and shadow of Apple's grid."""
    tile = superellipse(100)
    edge = tile.difference(tile.buffer(-(0.7 if px > 48 else 1.6)))
    return icon(LIGHT, 5 if px <= 48 else 7, "tile") + [(edge, "#0F246633")]


def mac(px):
    inner = round(px * 824 / 1024) if px > 32 else round(px * 0.9)
    tile = png(desktop(px), inner)
    out = Image.new("RGBA", (px, px))
    o = (px - inner) // 2
    if px > 32:
        sh = Image.new("RGBA", (px, px))
        sh.paste((0, 0, 0, 70), (o, o + round(px * 0.01)), tile.getchannel("A"))
        out = sh.filter(ImageFilter.GaussianBlur(px * 0.012))
    out.alpha_composite(tile, (o, o))
    return out


def ico(path, sizes=(16, 24, 32, 48, 64, 128, 256)):
    blobs = []
    for s in sizes:
        b = io.BytesIO()
        png(desktop(s), s).save(b, "PNG", optimize=True)
        blobs.append(b.getvalue())
    head, off = struct.pack("<HHH", 0, 1, len(sizes)), 6 + 16 * len(sizes)
    for s, b in zip(sizes, blobs):
        head += struct.pack("<BBBBHHII", s % 256, s % 256, 0, 0, 1, 32, len(b), off)
        off += len(b)
    path.write_bytes(head + b"".join(blobs))


def main():
    here = Path(__file__).parent
    w7, w5 = wordmark(7), wordmark(5)

    def word(w, ink, line):
        rows, dash, (W, H), _ = w
        return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {num(W)} {num(H)}"><path d="{d(*rows)}" fill="{ink}"/><path d="{d(dash)}" fill="{line}"/></svg>'

    for name, t in (("light", LIGHT), ("dark", DARK)):
        write(here / f"wordmark-{name}.svg", word(w7, t[1], t[2]) + "\n")
        write(here / f"wordmark-small-{name}.svg", word(w5, t[1], t[2]) + "\n")
        write(here / f"icon-{name}.svg", svg(icon(t, shape="tile")) + "\n")

    # iPhone and iPad: white, black in dark mode, grey for the tinted look.
    a = FL / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    save(a / "AppIcon.png", png(icon(LIGHT), 1024), opaque=True)
    save(a / "AppIcon-Dark.png", png(icon(DARK), 1024), opaque=True)
    save(a / "AppIcon-Tinted.png", png(icon(("#000000", "#FFFFFF", "#9A9A9A")), 1024), opaque=True)
    for px in (16, 32, 64, 128, 256, 512, 1024):
        save(FL / f"macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_{px}.png", mac(px))
    ico(FL / "windows/runner/resources/app_icon.ico")

    # Android: 108 units, of which a mask shows the middle 72 or fewer; the
    # V stays inside the 66 unit circle that every mask shows.
    res = FL / "android/app/src/main/res"
    small = dict(v=45, x=26.5)
    for dpi, k in (("mdpi", 1), ("hdpi", 1.5), ("xhdpi", 2), ("xxhdpi", 3), ("xxxhdpi", 4)):
        m = res / f"mipmap-{dpi}"
        px = round(108 * k)
        save(m / "ic_launcher_background.png", Image.new("RGB", (px, px), LIGHT[0]))
        save(m / "ic_launcher_foreground.png", png(icon(LIGHT, shape="none", **small), px))
        save(m / "ic_launcher_monochrome.png", png(icon(LIGHT, shape="none", mono=True, **small), px))
        save(m / "ic_launcher.png", png(desktop(round(48 * k)), round(48 * k)))
    # The notification icon: one colour, five stripes.
    rows, dash = mark(5)
    f = lambda g: affinity.translate(affinity.scale(g, 0.19, 0.19, origin=(0, 0)), 1.6, 2.5).intersection(box(0, 0, 23, 24))
    fine = lambda g: re.sub(r"[\d.]+", lambda m: f"{float(m[0]) / 10:g}", d(affinity.scale(g, 10, 10, origin=(0, 0))))
    write(
        res / "drawable/ic_vpn.xml",
        '<!-- Made by design/brand/brand.py -->\n<vector xmlns:android="http://schemas.android.com/apk/res/android"\n    android:width="24dp" android:height="24dp"\n'
        f'    android:viewportWidth="24" android:viewportHeight="24">\n    <path android:fillColor="#FFFFFFFF"\n        android:pathData="{"".join(fine(f(g)) for g in rows + [dash])}"/>\n</vector>\n',
    )

    # The drawings the apps paint and animate themselves.
    (r7, d7, s7, o7), (r5, d5, s5, _) = w7, w5
    m7, m5 = mark(7)[0], mark(5)[0]
    g7 = Grid(7)
    dash7 = [num(v) for v in (mark(7)[1].bounds[0], g7.mid * g7.pitch, g7.stripe)]
    write(
        FL / "lib/ui/brand_data.dart",
        "// Made by design/brand/brand.py. Rows are parted by '/', pieces by ';'.\n// dart format off\n"
        f"const wordSize = ({num(s7[0])}, {num(s7[1])});\nconst wordRows = '{data(r7)}';\nconst wordDash = '{data([d7])}';\n"
        f"\n/// The name without its V, for the opening animation.\nconst wordRestRows = '{data(o7)}';\n"
        f"\n/// Five stripes, for small sizes.\nconst wordSmallRows = '{data(r5)}';\nconst wordSmallDash = '{data([d5])}';\n"
        f"\n/// The V, and where a dash leaves it: left end, top, height.\nconst markRows = '{data(m7)}';\nconst markDash = ({', '.join(dash7)});\n",
    )
    write(
        FL / "apple/VPNHubUI/Sources/VPNHubUI/BrandData.swift",
        '// Made by design/brand/brand.py. Rows are parted by "/", pieces by ";".\nimport CoreGraphics\n\nenum BrandData {\n'
        f"    static let wordSize = CGSize(width: {num(s7[0])}, height: {num(s7[1])})\n    static let wordRows = \"{data(r7)}\"\n    static let wordDash = \"{data([d7])}\"\n"
        f"    /// The name without its V, for the opening animation.\n    static let wordRestRows = \"{data(o7)}\"\n"
        f"    /// The V, and where a dash leaves it: left end, top, height.\n    static let markRows = \"{data(m7)}\"\n    static let markDash: (x: CGFloat, y: CGFloat, height: CGFloat) = ({', '.join(dash7)})\n"
        f"    /// Five stripes, for small sizes.\n    static let markSmallRows = \"{data(m5)}\"\n}}\n",
    )

    # What iOS shows before the app draws: the V, 88 points high, as the
    # opening animation starts.
    li = FL / "ios/Runner/Assets.xcassets/LaunchImage.imageset"
    for dark, t in ((False, LIGHT), (True, DARK)):
        for k in (1, 2, 3):
            px = 88 * k
            sq = png([(affinity.translate(r, 10, 0), t[1]) for r in m7], px)
            save(li / f"LaunchImage{'-Dark' if dark else ''}{'' if k == 1 else f'@{k}x'}.png", sq)

    # Web pages: the V in the browser tab, the name on the page.
    tab = (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><style>.g{fill:#fff}.v{fill:#0F2466}.l{fill:#2F62F0}'
        "@media(prefers-color-scheme:dark){.g{fill:#000}.v{fill:#fff}.l{fill:#5E8DFF}}</style>"
    )
    rows, dash = mark(5)
    f = lambda g: affinity.translate(affinity.scale(g, 0.74, 0.74, origin=(0, 0)), V_X, 13)
    tab += f'<rect class="g" width="100" height="100" rx="23"/><path class="v" d="{d(*map(f, rows))}"/><path class="l" d="{d(f(dash).intersection(box(0, 0, 100, 100)))}"/></svg>'
    name = f'viewBox="0 0 {num(s5[0])} {num(s5[1])}"><path d="{d(*r5)}"/><path class="dash" d="{d(d5)}"/>'
    web = ROOT / "server/hub/internal/web"
    uri = "data:image/svg+xml," + tab.replace("%", "%25").replace("#", "%23").replace("<", "%3C").replace(">", "%3E").replace('"', "'")
    replace(web / "static/index.html", r'<link rel="icon" href="data:[^"]*">', f'<link rel="icon" href="{uri}">')
    replace(web / "static/index.html", r'<symbol id="i-word".*?</symbol>', f'<symbol id="i-word" {name}</symbol>')
    inline = f'<svg class="word" role="img" aria-label="VPN-HUB" {name}</svg>'
    for p in (web / "static/passkey.html", web / "openpage.go", ROOT / "clients/openwrt/files/portal/index.html", ROOT / "clients/openwrt/luci-theme-vhos/root/usr/share/ucode/luci/template/themes/vhos/wordmark.ut"):
        replace(p, r'<svg class="word".*?</svg>', inline)
    write(ROOT / "clients/openwrt/luci-theme-vhos/root/www/luci-static/vhos/logo.svg", tab)
    # The opening animation of the web pages.
    js = (here / "opening.js").read_text()
    ends = d7.bounds
    for k, v in (("size", f"{num(s7[0])}, {num(s7[1])}"), ("dash", ", ".join(dash7)), ("dash_end", f"{num(ends[0])}, {num(ends[2])}"), ("mark", data(m7)), ("rest", data(o7))):
        js = js.replace(f"/*{k}*/", v)
    write(web / "static/opening.js", js)
    write(ROOT / "clients/openwrt/luci-theme-vhos/root/www/luci-static/vhos/opening.js", js)
    replace(ROOT / "clients/openwrt/files/portal/index.html", r'<script id="opening">.*?</script>', f'<script id="opening">\n{js}</script>')
    shot = Image.new("RGBA", (704, 220))
    for i, t in enumerate((LIGHT, DARK, ("#2A2A2E", "#FFFFFF", "#9A9A9A"))):
        shot.alpha_composite(png(icon(t, shape="tile") + ([] if i else desktop(200)[-1:]), 200), (10 + i * 242, 10))
    save(ROOT / "docs/screenshots/app/icon.png", shot)


if __name__ == "__main__":
    main()
