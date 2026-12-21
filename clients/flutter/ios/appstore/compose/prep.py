"""Cleans raw store screenshots before framing.

iPad: paints over the status bar's clock and date (the simulator ignores the
9:41 override there). iPhone: nothing (the frame draws the Dynamic Island).
Usage: prep.py RAW_DIR OUT_DIR
"""
import glob
import os
import sys

from PIL import Image, ImageDraw

raw, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
for f in sorted(glob.glob(os.path.join(raw, "*store-*.png"))):
    im = Image.open(f).convert("RGB")
    if "ipad" in os.path.basename(f):
        bg = im.getpixel((620, 30))
        ImageDraw.Draw(im).rectangle((20, 0, 560, 62), fill=bg)
    im.save(os.path.join(out, os.path.basename(f).replace("ios-", "")))
    print("prepped", os.path.basename(f))
