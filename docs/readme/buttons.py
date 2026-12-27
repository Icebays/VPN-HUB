#!/usr/bin/env python3
"""Draws the README buttons (docs/readme/btn/*.svg): one file per button, for light and dark pages.

  pip install fonttools
  python3 docs/readme/buttons.py Inter.ttf NotoSansTC.ttf NotoSansSC.ttf ICONS

The fonts are the variable ones (SIL Open Font License). ICONS is a folder with android.svg, apple.svg, linux.svg
and openwrt.svg from Simple Icons (CC0). The words become outlines, so the buttons look the same everywhere,
and a button is as wide in every language as in the longest one.
"""
import os
import re
import sys

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

inter, tc, sc, icons = sys.argv[1:5]
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "btn")
os.makedirs(out, exist_ok=True)


def font(path, weight):
    f = TTFont(path)
    axes = {a.axisTag: a.defaultValue for a in f["fvar"].axes}
    axes["wght"] = weight
    return instantiateVariableFont(f, axes)


FONTS = {"en": [font(inter, 600)], "zh-Hant": [font(inter, 600), font(tc, 600)], "zh-Hans": [font(inter, 600), font(sc, 600)]}
SIZE, H, R = 16, 44, 12


def words(text, lang):
    """The outline of a text, its baseline at 0, and its width."""
    d, x = "", 0.0
    for ch in text:
        f = next(f for f in FONTS[lang] if ord(ch) in f.getBestCmap())
        s = SIZE / f["head"].unitsPerEm
        name, glyphs = f.getBestCmap()[ord(ch)], f.getGlyphSet()
        pen = SVGPathPen(glyphs, ntos=lambda v: f"{v:.2f}".rstrip("0").rstrip("."))
        glyphs[name].draw(TransformPen(pen, (s, 0, 0, -s, x, 0)))
        d += pen.getCommands()
        x += glyphs[name].width * s
    return d, x


def icon(name):
    if name == "windows":
        return "M0 0h11.4v11.4H0zM12.6 0H24v11.4H12.6zM0 12.6h11.4V24H0zM12.6 12.6H24V24H12.6z"
    return re.search(r' d="([^"]+)"', open(os.path.join(icons, name + ".svg")).read()).group(1)


# fill, words, outline
LOOKS = {
    "solid": {"light": ("#0f2466", "#fff", None), "dark": ("#fff", "#0f2466", None)},
    "soft": {"light": ("#eef0f6", "#0f2466", None), "dark": ("#21283b", "#e8ecf8", None)},
    "line": {"light": ("none", "#5b6478", "#d5d9e4"), "dark": ("none", "#a3acc2", "#3a4256")},
}


def button(name, text, lang, look, width, ic=None, h=H, r=R):
    d, w = words(text, lang)
    iw = 28 if ic else 0
    x = (width - w - iw) / 2
    for page, (fill, ink, line) in LOOKS[look].items():
        s = f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{h}" viewBox="0 0 {width} {h}"><title>{text}</title>'
        s += f'<rect x=".5" y=".5" width="{width - 1}" height="{h - 1}" rx="{r}" fill="{fill}"' + (f' stroke="{line}"' if line else "") + "/>"
        if ic:
            s += f'<path transform="translate({x:.1f} {h / 2 - 9}) scale(.75)" fill="{ink}" d="{icon(ic)}"/>'
        s += f'<path transform="translate({x + iw:.1f} {h / 2 + 5.8})" fill="{ink}" d="{d}"/></svg>\n'
        open(os.path.join(out, f"{name}-{page}.svg"), "w").write(s)


for name, ic, text in [("android", "android", "Android"), ("macos", "apple", "macOS"), ("windows", "windows", "Windows"),
                       ("linux", "linux", "Linux"), ("openwrt", "openwrt", "OpenWrt")]:
    button(name, text, "en", "soft", 136, ic)

LANGS = {"en": "English", "zh-Hant": "繁體中文", "zh-Hans": "简体中文"}
for lang, text in LANGS.items():
    button("lang-" + lang + "-on", text, lang, "solid", 104, h=36, r=18)
    button("lang-" + lang, text, lang, "line", 104, h=36, r=18)

for name, look, texts in [
    ("start", "solid", ("Get started", "開始使用", "开始使用")),
    ("guide", "line", ("Guide", "使用說明", "使用说明")),
    ("releases", "line", ("Releases", "所有版本", "所有版本")),
    ("changelog", "line", ("Changelog", "更新紀錄", "更新记录")),
]:
    for lang, text in zip(LANGS, texts):
        button(f"{name}-{lang}", text, lang, look, 136)
print(len(os.listdir(out)), "files")
