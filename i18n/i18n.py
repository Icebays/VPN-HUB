#!/usr/bin/env python3
"""The app's languages.

The code has its texts in Traditional Chinese: tr('…') in Dart, L("…") in
Swift, T("…") in Kotlin; the router, its setup page and the server write
theirs in Traditional Chinese too, and the apps translate those as they
arrive. strings.json has the others for each text:

    "已和路由器「{}」配對": ["简体中文", "廣東話", "English"]

{} stands for a value; a translation that needs another order writes {1}
{0}. An empty 廣東話 is the same as the Traditional Chinese.

    i18n/i18n.py          write the generated files
    i18n/i18n.py check    fail if a text has no translation, or a generated
                          file is not up to date (CI)
    i18n/i18n.py missing  list the texts without a translation, as JSON
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HAN = re.compile(r"[\u3400-\u9fff]")
STRINGS = os.path.join(ROOT, "i18n", "strings.json")
APP = "clients/flutter/"
SWIFT = APP + "apple/VPNHubUI/Sources/VPNHubUI/"
PORTAL = "clients/openwrt/files/portal/index.html"
ROUTER = "clients/openwrt/files/router.uc"
OWN = "clients/openwrt/files/own.uc"


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read()


def files(*patterns):
    out = []
    for p in patterns:
        out += [os.path.relpath(f, ROOT) for f in sorted(glob.glob(os.path.join(ROOT, p), recursive=True))]
    return out


def unescape(s):
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m[1], m[1]), s, flags=re.S)


# ---- finding the texts ----


def scan(s, i, quotes, holes):
    """The literal at s[i]: (end, its text with {} for each value, the
    code of the values). holes: how a value starts, e.g. '${' or '\\('."""
    q = s[i]
    q3 = q * 3 if s.startswith(q * 3, i) and quotes != "js" else q
    i += len(q3)
    text, inner = "", []
    while not s.startswith(q3, i):
        for h in holes:
            if s.startswith(h, i):
                j = close(s, i + len(h) - 1, quotes, holes)
                inner.append(s[i + len(h) : j - 1])
                text += "{}"
                i = j
                break
        else:
            if s[i] == "\\":
                text += s[i : i + 2]
                i += 2
            elif s[i] == "$" and "${" in holes and re.match(r"[A-Za-z_]", s[i + 1 : i + 2] or " ") and q != "`":
                m = re.compile(r"\w+", re.A).match(s, i + 1)
                text += "{}"
                i = m.end()
            else:
                text += s[i]
                i += 1
    return i + len(q3), text, inner


def close(s, i, quotes, holes):
    depth = 0
    while True:
        if s[i] in "\"'`" and not (quotes == "swift" and s[i] != '"'):
            i = scan(s, i, quotes, holes)[0]
            continue
        if s[i] in "([{":
            depth += 1
        elif s[i] in ")]}":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1


def literals(s, lang):
    """(position, text) of every literal outside comments, also the ones
    inside another's values."""
    holes = {"swift": ["\\("], "dart": ["${"], "js": ["${"], "kotlin": ["${"], "go": []}[lang]
    marks = '"' if lang in ("swift", "kotlin", "go") else "'\"`" if lang == "js" else "'\""
    i, out = 0, []
    while i < len(s):
        if s.startswith("//", i):
            i = s.find("\n", i) if "\n" in s[i:] else len(s)
        elif s.startswith("/*", i):
            i = s.index("*/", i) + 2
        elif lang == "swift" and s.startswith('#"', i):
            i = s.index('"#', i) + 2
        elif lang in ("js", "go") and s[i] == "'" and lang == "go":
            i += len(re.compile(r"'(\\.|[^'])*'").match(s, i)[0])
        elif lang == "js" and s[i] == "/" and re.search(r"[(,=:!&|]\s*$", s[max(0, i - 20) : i]):
            i += len(re.compile(r"/(\\.|\[(\\.|[^\]])*\]|[^/\\])+/\w*").match(s, i)[0])
        elif lang == "dart" and s[i] == "r" and s[i + 1 : i + 2] in ("'", '"') and not re.match(r"\w", s[i - 1]):
            i = s.index(s[i + 1], i + 2) + 1
        elif s[i] in marks:
            j, text, inner = scan(s, i, lang, holes)
            out.append((i, unescape(text)))
            for c in inner:
                out += [(i, t) for _, t in literals(c, lang)]
            i = j
        else:
            i += 1
    return out


def shell_texts(s, before):
    """The "…" after each match of before, with {} for $x, ${x} and $(…)."""
    out = []
    for m in re.finditer(before, s):
        i, text = m.end(), ""
        while s[i] != '"':
            if s.startswith("$(", i):
                i, text = close(s, i + 1, "swift", []), text + "{}"
            elif s.startswith("${", i):
                j = s.index("}", i)
                name, _, rest = s[i + 2 : j].partition(":")
                if rest.startswith("-"):
                    out.append(rest[1:])
                text += "" if rest.startswith("+") else "{}"
                i = j + 1
            elif s[i] == "$":
                i = re.compile(r"\w+").match(s, i + 1).end()
                text += "{}"
            else:
                text += s[i]
                i += 1
        out.append(text)
    return out


def go_texts(s):
    """Go joins its texts with +, and formats them with %."""
    s = "\n".join(l for l in s.split("\n") if not re.search(r"log\.|^\s*//", l))
    lit = r'"(?:[^"\\\n]|\\.)*"'
    out = []
    for m in re.finditer(lit + r"(?:\s*\+\s*(?:[^\"+\n]|\([^()\n]*\))+?\s*\+\s*" + lit + r")*(?:\s*\+\s*[\w.()]+)?", s):
        parts = re.split("(" + lit + ")", m[0])
        t = "".join(unescape(p[1:-1]) if p.startswith('"') else "{}" if p.strip(" +") else "" for p in parts)
        out.append(re.sub(r"%[-0-9.]*[a-z]", "{}", t))
    return out


def used():
    """{text: where}, for the apps, and the same for the setup page."""
    app, page = {}, {}

    def add(to, where, texts):
        for t in texts:
            t = t.removeprefix("error:")
            if HAN.search(t) and t != "默认":  # DNSPod's own word
                to.setdefault(t, where)

    for f in files(APP + "lib/**/*.dart"):
        if not f.endswith(("i18n.dart", "i18n_data.dart")):
            add(app, f, [t for _, t in literals(read(f), "dart")])
    for f in files(SWIFT + "*.swift", APP + "ios/*/*.swift", APP + "macos/*/*.swift"):
        if not f.endswith(("Strings.swift", "DemoBackend.swift")):
            add(app, f, [t for _, t in literals(read(f), "swift")])
    for f in files(APP + "android/app/src/main/kotlin/**/*.kt"):
        if not f.endswith("Strings.kt"):
            add(app, f, [t for _, t in literals(read(f), "kotlin")])
    for f in (ROUTER, OWN):
        add(app, f, [t for _, t in literals(re.sub(r"(?m)^#!.*|^\s*//.*", "", read(f)), "js")])
    add(app, "services.json", [s["name"] for s in json.loads(read("clients/openwrt/files/services.json"))])
    add(app, "vpnhub-router-api", re.findall(r'fail "[^"]*" "([^"]*)"', re.sub(r"\$\{?\w+\}?", "{}", read("clients/openwrt/vpnhub-router-api"))))
    client = read("clients/openwrt/vpnhub-client")
    add(app, "vpnhub-client", shell_texts(client, r'(?:err|errs|msg|why|DD_ERR)="'))
    add(app, "vpnhub-client", shell_texts(client, r'(?:import_state failed|up_fail|try_lines) "'))
    client = re.sub(r"\$\{?\w+\}?", "{}", client)
    a = client.index("ddns_check_conf() {")
    add(app, "vpnhub-client", re.findall(r'echo "([^"]*)"', client[a : client.index("\n}", a)]))
    for f in files("server/hub/internal/**/*.go"):
        if not f.endswith(("_test.go", "openpage.go", "routerwatch.go", "gen/client.go", "gen/share.go")):
            add(app, f, go_texts(read(f)))
    # The setup page: its own, and what the router may answer to it.
    html = re.sub(r"/\*i18n\*/.*?/\*end\*/", "", read(PORTAL), flags=re.S)
    script = html[html.index("<script>") + 8 : html.rindex("</script>")]
    body = html[html.index("<body>") : html.index("<script>")]
    body = re.sub(r"<select id=\"lang\".*?</select>", "", body, flags=re.S)
    add(page, PORTAL, [t.strip() for t in re.findall(r">([^<]+)<", body)] + re.findall(r'placeholder="([^"]*)"', body))
    add(page, PORTAL, [t for _, t in literals(script, "js")])
    uc = read(ROUTER)
    for name in ("set_wan", "check_wifi_name", "op_setup", "op_setup_wan", "op_setup_finish", "set_root_password_checked"):
        m = re.search(r"(?m)^function " + name + r"\b.*?^}", uc, flags=re.S)
        if m:
            add(page, ROUTER, [t for _, t in literals(m[0], "js")])
    for t in re.findall(r"(?m)^function check_(?:ssid|key).*?^}", uc, flags=re.S):
        add(page, ROUTER, [x for _, x in literals(t, "js")])
    for t, where in page.items():
        app.setdefault(t, where)
    push = {}
    for m in re.finditer(r"\b(?:notice|rollback|push_send)\(", uc):
        end = close(uc, m.end() - 1, "js", ["${"])
        add(push, ROUTER, [t for _, t in literals(uc[m.start() : end], "js")])
    return app, page, push


# ---- writing ----


def dart(table):
    def q(s):
        return "'" + s.replace("\\", "\\\\").replace("'", "\\'").replace("$", "\\$").replace("\n", "\\n") + "'"

    rows = "".join(f"  {q(k)}: [{', '.join(map(q, v))}],\n" for k, v in table.items())
    return "// Written by i18n/i18n.py from i18n/strings.json.\n// dart format off\nconst i18nTable = <String, List<String>>{\n" + rows + "};\n"


def lines(table):
    return "\n".join("\t".join(x.replace("\n", "\\n") for x in [k, *v]) for k, v in table.items())


def swift(table):
    return (
        "// Written by i18n/i18n.py from i18n/strings.json: one text a line,\n// zh-Hant, zh-Hans, yue and en, with tabs between.\n"
        'let stringTable = #"""\n' + lines(table) + '\n"""#\n'
    )


def kotlin(table):
    def q(s):
        return json.dumps(s, ensure_ascii=False).replace("$", "\\$")

    rows = "".join(f"    {q(k)} to arrayOf({', '.join(map(q, v))}),\n" for k, v in table.items())
    return "// Written by i18n/i18n.py from i18n/strings.json.\npackage com.vpnhub.vpnhub\n\nval stringTable = mapOf(\n" + rows + ")\n"


def outputs(table):
    app, page, push = used()
    everything = {k: [v[0], v[1] or k, v[2]] for k, v in table.items()}
    pick = lambda keys: {k: everything[k] for k in sorted(keys) if k in everything}
    kt = {t for f in files(APP + "android/app/src/main/kotlin/**/*.kt") if not f.endswith("Strings.kt") for _, t in literals(read(f), "kotlin") if HAN.search(t)}
    compact = lambda t: json.dumps(t, ensure_ascii=False, separators=(",", ":"))
    html = read(PORTAL)
    a, b = html.index("/*i18n*/") + 8, html.index("/*end*/")
    return {
        APP + "lib/i18n_data.dart": dart(everything),
        SWIFT + "Strings.swift": swift(everything),
        APP + "android/app/src/main/kotlin/com/vpnhub/vpnhub/Strings.kt": kotlin(pick(kt)),
        PORTAL: html[:a] + compact(pick(page)) + html[b:],
        # What the router pushes to a phone.
        "clients/openwrt/files/lang.json": "{\n" + ",\n".join(f"{compact(k)}:{compact(v)}" for k, v in pick(push).items()) + "\n}\n",
    }


def main():
    table = json.loads(read("i18n/strings.json")) if os.path.exists(STRINGS) else {}
    app, _, _ = used()
    missing = [k for k in app if k not in table]
    if sys.argv[1:] == ["missing"]:
        print(json.dumps({k: app[k] for k in missing}, ensure_ascii=False, indent=0))
        return 0
    bad = [f"no translation: {k!r} ({app[k]})" for k in missing]
    bad += [f"not used any more: {k!r}" for k in table if k not in app]
    for k, v in table.items():
        n = k.count("{}")
        for t in v:
            holes = re.findall(r"\{(\d*)\}", t)
            if (len(v) != 3 or not v[0] or not v[2]) or ((t or v[1]) and (len(holes) != n or (any(holes) and sorted(map(int, holes)) != list(range(n))))):
                bad.append(f"check: {k!r} -> {t!r}")
    out = outputs(table)
    if sys.argv[1:] == ["check"]:
        bad += [f"run i18n/i18n.py: {p} is not up to date" for p, t in out.items() if not os.path.exists(os.path.join(ROOT, p)) or read(p) != t]
    else:
        for p, t in out.items():
            with open(os.path.join(ROOT, p), "w", encoding="utf-8") as f:
                f.write(t)
    print("\n".join(bad) or f"{len(table)} texts, all translated")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
