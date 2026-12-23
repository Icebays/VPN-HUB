#!/usr/bin/env python3
"""Builds the home screen's world map from Natural Earth (public domain).

    curl -LO https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_110m_admin_0_countries.geojson
    curl -LO https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_10m_airports.geojson
    python3 tool/build_map.py ne_110m_admin_0_countries.geojson ne_10m_airports.geojson assets/map

Writes:

  world.bin    country outlines. Little-endian: b"VHM1", u16 country count;
               per country: 2 bytes ISO 3166 alpha-2, u16 ring count; per
               ring: u16 point count, then (i16 lon, i16 lat) in 1/100 degree.
  places.json  {"countries": {"HK": [lon, lat, "香港"]},
                "airports": {"HKG": [lon, lat, "HK"]}}: where to put a
               country (Natural Earth's label point) and the airport codes
               Cloudflare names its data centres after (`colo=` in
               /cdn-cgi/trace), so a server or the phone can be placed by
               the data centre it reaches.
"""
import json
import struct
import sys

# Too small for the 110m outlines, but common server locations.
EXTRA = {
    "HK": (114.17, 22.32, "香港"),
    "MO": (113.55, 22.17, "澳門"),
    "SG": (103.82, 1.35, "新加坡"),
    "BH": (50.56, 26.07, "巴林"),
    "MT": (14.45, 35.90, "馬耳他"),
    "LU": (6.13, 49.61, "盧森堡"),
    "MU": (57.55, -20.25, "毛里裘斯"),
    "MV": (73.51, 4.18, "馬爾代夫"),
    "AD": (1.52, 42.51, "安道爾"),
    "LI": (9.55, 47.14, "列支敦士登"),
    "MC": (7.42, 43.74, "摩納哥"),
}


# Short everyday names in place of the formal ones.
SHORT = {"CN": "中國", "TW": "台灣", "KR": "南韓", "KP": "北韓", "US": "美國", "GB": "英國", "RU": "俄羅斯", "VN": "越南", "LA": "老撾", "IR": "伊朗", "SY": "敘利亞"}


def iso2(p):
    for k in ("ISO_A2", "ISO_A2_EH", "WB_A2"):
        v = p.get(k) or ""
        if len(v) == 2 and v.isalpha():
            return v.upper()
    return None


def rings_of(geom):
    if geom["type"] == "Polygon":
        return geom["coordinates"]
    if geom["type"] == "MultiPolygon":
        return [r for poly in geom["coordinates"] for r in poly]
    return []


def inside(x, y, ring):
    hit = False
    j = len(ring) - 1
    for i in range(len(ring)):
        xi, yi = ring[i][0], ring[i][1]
        xj, yj = ring[j][0], ring[j][1]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            hit = not hit
        j = i
    return hit


def names(out):
    """Adds each country's name in Simplified Chinese and English to
    places.json (CLDR's short ones; needs `pip install babel`)."""
    from babel import Locale

    special = {"HK": ("香港", "Hong Kong"), "MO": ("澳门", "Macau"), "TW": ("台湾", "Taiwan"), "GB": ("英国", "United Kingdom"), "US": ("美国", "United States")}
    hans, en = Locale("zh", script="Hans").territories, Locale("en").territories
    path = f"{out}/places.json"
    data = json.load(open(path, encoding="utf-8"))
    for code, p in data["countries"].items():
        p[3:] = special.get(code) or (hans.get(code, p[2]), en.get(code, code))
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, separators=(",", ":"), sort_keys=True)


def main(countries_path, airports_path, out):
    countries = json.load(open(countries_path, encoding="utf-8"))["features"]
    blob = bytearray(b"VHM1")
    shapes = []
    places = {}
    for f in countries:
        p = f["properties"]
        code = iso2(p)
        if code is None or code == "AQ":  # no Antarctica on the map
            continue
        rings = []
        for ring in rings_of(f["geometry"]):
            pts = [(round(x * 100), round(y * 100)) for x, y in ring]
            # Drop repeated points left by the rounding.
            pts = [q for k, q in enumerate(pts) if k == 0 or q != pts[k - 1]]
            if len(pts) >= 4:
                rings.append(pts)
        if not rings:
            continue
        shapes.append((code, rings, f["geometry"]))
        name = SHORT.get(code) or p.get("NAME_ZHT") or p.get("NAME_ZH") or p.get("NAME") or code
        places[code] = [round(p["LABEL_X"], 2), round(p["LABEL_Y"], 2), name]
    for code, (x, y, name) in EXTRA.items():
        places.setdefault(code, [x, y, name])

    blob += struct.pack("<H", len(shapes))
    for code, rings, _ in shapes:
        blob += code.encode("ascii") + struct.pack("<H", len(rings))
        for pts in rings:
            blob += struct.pack("<H", len(pts))
            for x, y in pts:
                blob += struct.pack("<hh", x, y)

    airports = {}
    for f in json.load(open(airports_path, encoding="utf-8"))["features"]:
        p = f["properties"]
        code = (p.get("iata_code") or "").strip().upper()
        if len(code) != 3 or not code.isalpha():
            continue
        x, y = f["geometry"]["coordinates"][:2]
        # The small places first: the coarse outline of a neighbour may
        # cover them (Singapore inside Malaysia).
        near = min(EXTRA.items(), key=lambda kv: (kv[1][0] - x) ** 2 + (kv[1][1] - y) ** 2)
        country = near[0] if (near[1][0] - x) ** 2 + (near[1][1] - y) ** 2 < 0.15 else None
        for c, _, geom in [] if country else shapes:
            if any(inside(x, y, r) for r in rings_of(geom)):
                country = c
                break
        if country is None:
            # Coastal airports fall outside the coarse outlines: nearest
            # country label point.
            best = min(places.items(), key=lambda kv: (kv[1][0] - x) ** 2 + (kv[1][1] - y) ** 2)
            country = best[0]
        airports[code] = [round(x, 2), round(y, 2), country]

    open(f"{out}/world.bin", "wb").write(blob)
    with open(f"{out}/places.json", "w", encoding="utf-8") as fh:
        json.dump({"countries": places, "airports": airports}, fh, ensure_ascii=False, separators=(",", ":"), sort_keys=True)
    names(out)
    print(f"{len(shapes)} countries, {len(blob)} bytes; {len(places)} places, {len(airports)} airports")


if __name__ == "__main__":
    main(*sys.argv[1:4])
