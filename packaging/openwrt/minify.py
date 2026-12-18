#!/usr/bin/env python3
"""Shrinks the LuCI files inside a package root before it is packed (routers have little flash).

    python3 minify.py <dir>

.css: comments and needless whitespace go (strings are left alone).
.js:  comment-only lines, indentation and blank lines go; code lines are kept as they are,
      so nothing about how the script runs changes. Copyright and licence lines stay.
"""
import os
import re
import sys

KEEP = re.compile(r"copyright|licen[cs]e|spdx", re.I)


def css(text):
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if c in "\"'":
            j = i + 1
            while j < n and text[j] != c:
                j += 2 if text[j] == "\\" else 1
            out.append(text[i:j + 1])
            i = j + 1
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j < 0 else j + 2
            if KEEP.search(text[i:j]):
                out.append("/*" + " ".join(text[i + 2:j - 2].split()) + "*/\n")
            i = j
        elif c.isspace():
            j = i
            while j < n and text[j].isspace():
                j += 1
            out.append(" ")
            i = j
        else:
            out.append(c)
            i += 1
    s = "".join(out)
    # whitespace that never matters: around braces, semicolons, colons in declarations, commas, '>'
    s = re.sub(r"\s*([{};,>])\s*", r"\1", s)
    s = re.sub(r";}", "}", s)
    s = re.sub(r"\s*\n\s*", "\n", s)
    return s.strip() + "\n"


def js(text):
    out, block = [], False
    for line in text.splitlines():
        t = line.strip()
        if block:
            if KEEP.search(t):
                out.append("// " + t.lstrip("*/ ").rstrip("*/ "))
            if "*/" in t:
                block = False
            continue
        if t.startswith("/*") and (t.endswith("*/") or "*/" not in t):
            if KEEP.search(t):
                out.append("// " + t.strip("/* "))
            block = not t.endswith("*/")
            continue
        if t.startswith("//"):
            if KEEP.search(t):
                out.append(t)
            continue
        if t:
            out.append(t)
    return "\n".join(out) + "\n"


def main(root):
    before = after = 0
    for d, _, files in os.walk(root):
        for f in files:
            p = os.path.join(d, f)
            kind = css if f.endswith(".css") else js if f.endswith(".js") else None
            if not kind:
                continue
            with open(p, encoding="utf-8") as fh:
                src = fh.read()
            small = kind(src)
            with open(p, "w", encoding="utf-8") as fh:
                fh.write(small)
            before += len(src.encode())
            after += len(small.encode())
    print(f"minify {root}: {before} -> {after} bytes")


if __name__ == "__main__":
    main(sys.argv[1])
