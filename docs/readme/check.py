#!/usr/bin/env python3
"""Checks that the README and the pages in docs/ are laid out the same in every language and that no link is broken.

  python3 docs/readme/check.py

Run it after a change to one of the languages. The two video places in the README may hold a picture or a video link.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SETS = [[f"{p}{x}.md" for x in ("", ".zh-Hant", ".zh-Hans")] for p in ("README", "docs/guide", "docs/screenshots")]
LANG = r"(\.zh-Han[ts])?\.md|-(en|zh-Han[ts])(-on)?(?=-)|(?<=readme/)(en|zh-Han[ts])(?=/)"
problems = []


def shape(text):
    """What a page is made of, line by line, without its words."""
    text = re.sub(r"(<!-- VIDEO (\d).*?-->).*?(?=<!-- END VIDEO)", r"video \2\n", text, flags=re.S)
    out = []
    for line in text.split("\n"):
        kind = re.match(r"\s*(#+ |[-*] |\d+\. |> ?|```\w*|\|)?", line).group(0)
        links = [re.sub(LANG, "", u) for u in re.findall(r'(?:\]\(|src="|srcset="|href=")([^)"]+)', line)]
        links = [re.sub(r"&label=.*", "", u) for u in links]
        tags = re.findall(r"<(/?\w+)", re.sub(r"`[^`]*`", "", line))
        out.append((kind, line.count("|") if kind == "|" else 0, links, tags, bool(line.strip())))
    return out


for pages in SETS:
    texts = [open(os.path.join(ROOT, p), encoding="utf-8").read() for p in pages]
    first = shape(texts[0])
    for page, text in zip(pages[1:], texts[1:]):
        other = shape(text)
        if len(other) != len(first):
            problems.append(f"{page}: {len(other)} lines, {pages[0]} has {len(first)}")
        for i, (a, b) in enumerate(zip(first, other), 1):
            if a != b:
                problems.append(f"{page}: line {i} is not like {pages[0]}\n    {a}\n    {b}")
                break
    for page, text in zip(pages, texts):
        here = os.path.dirname(os.path.join(ROOT, page))
        for u in re.findall(r'(?:\]\(|src="|srcset="|href=")([^)"\s]+)', text):
            if u.startswith(("http", "vpnhub:")):
                continue
            path, _, anchor = u.partition("#")
            target = os.path.normpath(os.path.join(here, path)) if path else os.path.join(ROOT, page)
            if not os.path.exists(target):
                problems.append(f"{page}: {u} is missing")
            elif anchor and f'<a id="{anchor}">' not in open(target, encoding="utf-8").read():
                problems.append(f"{page}: {u} leads nowhere")

print("\n".join(problems) or "The languages match and every link works.")
sys.exit(bool(problems))
