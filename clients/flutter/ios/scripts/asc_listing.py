#!/usr/bin/env python3
"""Fills in the App Store listing through the App Store Connect API.

    asc_listing.py LISTING.json SHOTS_DIR

Sets, from LISTING.json (ios/appstore/listing.json): the app version and
its build, the text in each language, categories, age rating, content
rights, a free price, the countries (all but excludeTerritories), the
App Review notes, and the screenshots in SHOTS_DIR (ios-store-iphone-N.png,
ios-store-ipad-N.png, ios-store-duo-N.png). It never submits for review and never changes the
review contact details; App Privacy is not in the API at all.

Environment: as asc_signing.py (ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY),
plus APP_ID, VERSION (e.g. 3.3.1) and, optionally, REVIEW_LINK (the
test server link for App Review).
"""
import glob
import hashlib
import json
import os
import struct
import sys
import time
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_signing import call  # noqa: E402

EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
# 6.9" iPhone (1320 x 2868) and 13" iPad (2064 x 2752) in App Store Connect.
SHOT_TYPES = {"iphone": "APP_IPHONE_67", "ipad": "APP_IPAD_PRO_3GEN_129"}
AGE_NONE = [
    "alcoholTobaccoOrDrugUseOrReferences", "contests", "gamblingSimulated", "gunsOrOtherWeapons",
    "horrorOrFearThemes", "matureOrSuggestiveThemes", "medicalOrTreatmentInformation",
    "profanityOrCrudeHumor", "sexualContentGraphicAndNudity", "sexualContentOrNudity",
    "violenceCartoonOrFantasy", "violenceRealistic", "violenceRealisticProlongedGraphicOrSadistic",
]
AGE_FALSE = [
    "gambling", "lootBox", "unrestrictedWebAccess", "advertising", "ageAssurance",
    "healthOrWellnessTopics", "messagingAndChat", "parentalControls", "userGeneratedContent",
]

problems = []


class Fail(Exception):
    pass


def api(method, path, body=None):
    code, data = call(method, path, body)
    if code not in (200, 201, 204):
        errs = "; ".join(f"{e.get('title')}: {e.get('detail')}" for e in data.get("errors", [])) or str(data)[:400]
        raise Fail(f"{method} {path.split('?')[0]}: HTTP {code}: {errs}")
    return data


def section(name):
    def wrap(fn):
        def run(*a):
            print(f"\n== {name}")
            try:
                return fn(*a)
            except Fail as e:
                print(f"::error::{name}: {e}")
                problems.append(f"{name}: {e}")
        return run
    return wrap


def next_page(page):
    """The path of the next page of a list, or None."""
    nxt = page.get("links", {}).get("next")
    if not nxt:
        return None
    path = nxt.split("api.appstoreconnect.apple.com", 1)[1]
    return path[3:] if path.startswith("/v1/") else path


def rel(kind, id_):
    return {"data": {"type": kind, "id": id_}}


def find_app(bundle):
    apps = api("GET", f"/apps?filter[bundleId]={bundle}")["data"]
    apps = [a for a in apps if a["attributes"]["bundleId"] == bundle]
    if not apps:
        sys.exit(f"No app for {bundle} in App Store Connect.")
    return apps[0]


@section("App: content rights")
def content_rights(app):
    api("PATCH", f"/apps/{app['id']}", {"data": {"type": "apps", "id": app["id"], "attributes": {
        "contentRightsDeclaration": "DOES_NOT_USE_THIRD_PARTY_CONTENT"}}})
    print("does not use third-party content")


def editable_info(app):
    infos = api("GET", f"/apps/{app['id']}/appInfos")["data"]
    for i in infos:
        st = i["attributes"].get("state") or i["attributes"].get("appStoreState")
        if st not in ("READY_FOR_DISTRIBUTION", "READY_FOR_SALE", "REPLACED_WITH_NEW_INFO"):
            return i
    return infos[0]


@section("App information: categories")
def categories(info, cfg):
    api("PATCH", f"/appInfos/{info['id']}", {"data": {"type": "appInfos", "id": info["id"], "relationships": {
        "primaryCategory": rel("appCategories", cfg["primaryCategory"]),
        "secondaryCategory": rel("appCategories", cfg["secondaryCategory"])}}})
    print(cfg["primaryCategory"], "/", cfg["secondaryCategory"])


@section("App information: names, subtitles, privacy policy")
def info_localizations(info, cfg, app):
    have = {x["attributes"]["locale"]: x for x in api("GET", f"/appInfos/{info['id']}/appInfoLocalizations")["data"]}
    name = next((x["attributes"]["name"] for x in have.values() if x["attributes"].get("name")), app["attributes"]["name"])
    for loc, text in cfg["locales"].items():
        attrs = {"subtitle": text["subtitle"], "privacyPolicyUrl": cfg["privacyPolicyUrl"]}
        if text.get("name"):
            # Names are unique per language across the whole App Store.
            attrs["name"] = text["name"]
        try:
            if loc in have:
                api("PATCH", f"/appInfoLocalizations/{have[loc]['id']}", {"data": {
                    "type": "appInfoLocalizations", "id": have[loc]["id"], "attributes": attrs}})
            else:
                api("POST", "/appInfoLocalizations", {"data": {"type": "appInfoLocalizations",
                    "attributes": dict({"name": name}, **attrs, locale=loc),
                    "relationships": {"appInfo": rel("appInfos", info["id"])}}})
            print(loc, "ok", f"(name {attrs['name']!r})" if "name" in attrs else "")
        except Fail as e:
            print(f"::error::App information {loc}: {e}")
            problems.append(f"App information {loc}: {e}")


@section("Age rating")
def age_rating(info):
    decl = api("GET", f"/appInfos/{info['id']}/ageRatingDeclaration")["data"]
    have = decl["attributes"]
    attrs = {k: "NONE" for k in AGE_NONE if k in have}
    attrs.update({k: False for k in AGE_FALSE if k in have})
    api("PATCH", f"/ageRatingDeclarations/{decl['id']}", {"data": {"type": "ageRatingDeclarations", "id": decl["id"], "attributes": attrs}})
    optional = ("kidsAgeBand", "gracRatingClassificationNumber", "developerAgeRatingInfoUrl", "ageRatingOverride",
                "ageRatingOverrideV2", "koreaAgeRatingOverride")
    unknown = [k for k, v in have.items() if v is None and k not in attrs and k not in optional]
    if unknown:
        print("::warning::Age rating questions not answered here (check on the website):", ", ".join(unknown))
    print("all answered none / no")


@section("Price: free")
def price(app):
    code, sched = call("GET", f"/apps/{app['id']}/appPriceSchedule?include=manualPrices")
    if code == 200 and sched.get("included"):
        print("a price is already set; leaving it")
        return
    points = api("GET", f"/apps/{app['id']}/appPricePoints?filter[territory]=USA&limit=200")["data"]
    free = [p for p in points if float(p["attributes"].get("customerPrice") or 1) == 0]
    if not free:
        raise Fail("no free price point found")
    api("POST", "/appPriceSchedules", {
        "data": {"type": "appPriceSchedules", "relationships": {
            "app": rel("apps", app["id"]),
            "baseTerritory": rel("territories", "USA"),
            "manualPrices": {"data": [{"type": "appPrices", "id": "${p1}"}]}}},
        "included": [{"type": "appPrices", "id": "${p1}", "attributes": {"startDate": None},
                      "relationships": {"appPricePoint": rel("appPricePoints", free[0]["id"])}}]})
    print("free")


@section("Availability")
def availability(app, cfg):
    skip = set(cfg["excludeTerritories"])
    code, cur = call("GET", f"/apps/{app['id']}/appAvailabilityV2")
    if code == 200 and cur.get("data"):
        aid = cur["data"]["id"]
        n = 0
        url = f"/v2/appAvailabilities/{aid}/territoryAvailabilities?limit=200&include=territory"
        while url:
            page = api("GET", url)
            for t in page["data"]:
                terr = t["relationships"]["territory"]["data"]["id"]
                want = terr not in skip
                if t["attributes"].get("available") != want:
                    api("PATCH", f"/territoryAvailabilities/{t['id']}", {"data": {
                        "type": "territoryAvailabilities", "id": t["id"], "attributes": {"available": want}}})
                    n += 1
            url = next_page(page)
        print(f"updated {n} countries; not in:", ", ".join(sorted(skip)))
        return
    terrs, url = [], "/territories?limit=200"
    while url:
        page = api("GET", url)
        terrs += [t["id"] for t in page["data"]]
        url = next_page(page)
    refs = [{"type": "territoryAvailabilities", "id": "${t%s}" % t} for t in terrs]
    included = [{"type": "territoryAvailabilities", "id": "${t%s}" % t, "attributes": {"available": t not in skip},
                 "relationships": {"territory": rel("territories", t)}} for t in terrs]
    api("POST", "/v2/appAvailabilities", {"data": {"type": "appAvailabilities",
        "attributes": {"availableInNewTerritories": True},
        "relationships": {"app": rel("apps", app["id"]), "territoryAvailabilities": {"data": refs}}},
        "included": included})
    print(f"{len(terrs) - len(skip & set(terrs))} countries; not in:", ", ".join(sorted(skip)))


def editable_version(app, version):
    vs = api("GET", f"/apps/{app['id']}/appStoreVersions?filter[platform]=IOS&limit=20")["data"]
    for v in vs:
        if v["attributes"]["appStoreState"] in EDITABLE:
            return v
    print(f"No version being prepared: making {version}")
    return api("POST", "/appStoreVersions", {"data": {"type": "appStoreVersions",
        "attributes": {"platform": "IOS", "versionString": version}, "relationships": {"app": rel("apps", app["id"])}}})["data"]


@section("Version: number, copyright, release")
def version_attrs(ver, version, cfg):
    api("PATCH", f"/appStoreVersions/{ver['id']}", {"data": {"type": "appStoreVersions", "id": ver["id"], "attributes": {
        "versionString": version, "copyright": cfg["copyright"], "releaseType": "MANUAL"}}})
    print(f"{version}, released by hand after approval")


@section("Version: build")
def version_build(app, ver, version):
    builds = api("GET", f"/builds?filter[app]={app['id']}&filter[preReleaseVersion.version]={version}"
                        f"&filter[processingState]=VALID&sort=-uploadedDate&limit=1")["data"]
    if not builds:
        raise Fail(f"no processed build of {version} yet (wait for TestFlight processing, then run again)")
    b = builds[0]
    api("PATCH", f"/appStoreVersions/{ver['id']}/relationships/build", rel("builds", b["id"]))
    print(f"build {b['attributes']['version']}")


def version_localizations(ver, cfg):
    print("\n== Version: text")
    have = {x["attributes"]["locale"]: x for x in api("GET", f"/appStoreVersions/{ver['id']}/appStoreVersionLocalizations")["data"]}
    out = {}
    for loc, text in cfg["locales"].items():
        attrs = {"description": text["description"], "keywords": text["keywords"], "promotionalText": text["promotionalText"],
                 "supportUrl": cfg["supportUrl"], "marketingUrl": cfg["marketingUrl"]}
        try:
            if loc in have:
                api("PATCH", f"/appStoreVersionLocalizations/{have[loc]['id']}", {"data": {
                    "type": "appStoreVersionLocalizations", "id": have[loc]["id"], "attributes": attrs}})
                out[loc] = have[loc]["id"]
            else:
                out[loc] = api("POST", "/appStoreVersionLocalizations", {"data": {"type": "appStoreVersionLocalizations",
                    "attributes": dict(attrs, locale=loc),
                    "relationships": {"appStoreVersion": rel("appStoreVersions", ver["id"])}}})["data"]["id"]
            print(loc, "ok")
        except Fail as e:
            print(f"::error::Version text {loc}: {e}")
            problems.append(f"Version text {loc}: {e}")
    return out


@section("App Review notes")
def review(ver, cfg):
    link = os.environ.get("REVIEW_LINK", "").strip()
    notes = cfg["reviewNotes"].replace("{TEST_LINK}", link or "(the test link is sent on request)")
    if not link:
        print("::warning::No REVIEW_LINK secret: the notes have no test server link yet. App Review needs one.")
    attrs = {"notes": notes, "demoAccountRequired": False}
    code, cur = call("GET", f"/appStoreVersions/{ver['id']}/appStoreReviewDetail")
    if code == 200 and cur.get("data"):
        if not cur["data"]["attributes"].get("contactPhone"):
            # Once it exists, Apple only takes changes with the contact
            # details, which stay out of this repository.
            print("::warning::Fill in the App Review contact (name, email, phone with +852) on the website first; "
                  "the notes there are from the first run.")
            return
        api("PATCH", f"/appStoreReviewDetails/{cur['data']['id']}", {"data": {
            "type": "appStoreReviewDetails", "id": cur["data"]["id"], "attributes": attrs}})
    else:
        api("POST", "/appStoreReviewDetails", {"data": {"type": "appStoreReviewDetails", "attributes": attrs,
            "relationships": {"appStoreVersion": rel("appStoreVersions", ver["id"])}}})
    print("notes set; sign-in not required" + ("; test link included" if link else ""))


def send_parts(operations, data):
    for op in operations:
        part = data[op["offset"]:op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], method=op["method"], data=part)
        for h in op.get("requestHeaders", []):
            req.add_header(h["name"], h["value"])
        urllib.request.urlopen(req, timeout=120).read()


def upload_one(set_id, path):
    data = open(path, "rb").read()
    shot = api("POST", "/appScreenshots", {"data": {"type": "appScreenshots",
        "attributes": {"fileName": os.path.basename(path), "fileSize": len(data)},
        "relationships": {"appScreenshotSet": rel("appScreenshotSets", set_id)}}})["data"]
    send_parts(shot["attributes"]["uploadOperations"], data)
    api("PATCH", f"/appScreenshots/{shot['id']}", {"data": {"type": "appScreenshots", "id": shot["id"], "attributes": {
        "uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
    return shot["id"]


@section("Screenshots")
def screenshots(locs, shots):
    files = {k: sorted(glob.glob(os.path.join(shots, f"*store-{k}-*.png"))) for k in SHOT_TYPES}
    if not any(files.values()):
        raise Fail(f"no *store-*.png in {shots}")
    made = []
    for loc, lid in locs.items():
        sets = {s["attributes"]["screenshotDisplayType"]: s["id"]
                for s in api("GET", f"/appStoreVersionLocalizations/{lid}/appScreenshotSets")["data"]}
        for kind, dtype in SHOT_TYPES.items():
            if not files[kind]:
                continue
            sid = sets.get(dtype) or api("POST", "/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                "attributes": {"screenshotDisplayType": dtype},
                "relationships": {"appStoreVersionLocalization": rel("appStoreVersionLocalizations", lid)}}})["data"]["id"]
            for old in api("GET", f"/appScreenshotSets/{sid}/appScreenshots")["data"]:
                api("DELETE", f"/appScreenshots/{old['id']}")
            for f in files[kind]:
                made.append((loc, os.path.basename(f), upload_one(sid, f)))
            print(f"{loc} {kind}: {len(files[kind])} uploaded")
    # Apple checks each image (size, format) after the upload.
    states = {}
    for _ in range(30 if made else 0):
        states = {m: api("GET", f"/appScreenshots/{m[2]}")["data"]["attributes"]["assetDeliveryState"] for m in made}
        if all(s["state"] in ("COMPLETE", "FAILED") for s in states.values()):
            break
        time.sleep(5)
    bad = [(m, s) for m, s in states.items() if s["state"] != "COMPLETE"]
    for (loc, name, _), s in bad:
        print(f"::error::{loc} {name}: {s['state']} {s.get('errors')}")
    if bad:
        raise Fail(f"{len(bad)} screenshot(s) not accepted")
    print(f"all {len(made)} accepted")


def png_size(path):
    with open(path, "rb") as f:
        return struct.unpack(">II", f.read(24)[16:24])


def duo_groups():
    """The placement groups for iPhone Duo screenshots: [(group, {specId:
    (width, height)}, how many fit)]. Apple asks to look these up rather
    than write them down."""
    refs = [d["attributes"] for d in api("GET", "/appAssetLibraryRefData?filter[features]=APP_STORE_VERSIONS")["data"]]

    def every(key):
        return [x for a in refs for x in a.get(key) or []]

    duo = {g["placementProfileGroupId"] for g in every("placementProfileGroups") if g.get("displayClassId") == "IPHONE_DUO"}
    dims = {i["specId"]: (i["dimensions"]["minWidth"], i["dimensions"]["minHeight"]) for i in every("imageSpecs")}
    limits = {g: lim["maxCount"] for f in every("features") if f["featureId"] == "APP_STORE_VERSIONS"
              for p in f["placementPolicies"] if p["placementType"] == "APP_SCREENSHOT"
              for lim in p["groupLimits"] for g in lim["groupIds"]}
    found = [(m["placementGroupId"], {x: dims[x] for x in m["specs"] if x in dims}, limits.get(m["placementGroupId"], 10))
             for t in every("placementTypes") if t["placementTypeId"] == "APP_SCREENSHOT"
             for m in t["specMappings"] if m["placementGroupId"] in duo]
    if not found:
        raise Fail("App Store Connect lists no iPhone Duo screenshots, only "
                   + ", ".join(sorted(g["placementProfileGroupId"] for g in every("placementProfileGroups"))))
    return found


@section("Screenshots: iPhone Duo")
def duo_screenshots(app, locs, shots):
    """Through the App Asset Library: the older screenshot sets have no
    iPhone Duo. Each file is uploaded once and placed in every language."""
    files = sorted(glob.glob(os.path.join(shots, "*store-duo-*.png")))
    if not files:
        print("none here")
        return
    # Which files go in which group (normally one group takes both displays).
    groups, specs, todo = [], set(), list(files)
    for group, sizes, limit in duo_groups():
        fits = [f for f in todo if png_size(f) in sizes.values()]
        todo = [f for f in todo if f not in fits]
        print(f"{group}: {len(fits)} of at most {limit}, sizes {sorted(sizes.values())}")
        if len(fits) > limit:
            raise Fail(f"{len(fits)} screenshots, but only {limit} fit")
        if fits:
            groups.append((group, fits))
            specs |= set(sizes)
    if todo:
        raise Fail("wrong size: " + ", ".join(f"{os.path.basename(f)} {png_size(f)}" for f in todo))
    library = api("GET", f"/apps/{app['id']}/assetLibrary")["data"]["id"]

    images = {}
    for f in files:
        data = open(f, "rb").read()
        img = api("POST", "/appAssetLibraryImages", {"data": {"type": "appAssetLibraryImages",
            "attributes": {"fileName": os.path.basename(f), "fileSize": len(data), "category": "APP_SCREENSHOTS_AND_PREVIEWS",
                           "referenceName": os.path.splitext(os.path.basename(f))[0]},
            "relationships": {"assetLibrary": rel("appAssetLibraries", library)}}})["data"]
        send_parts(img["attributes"]["uploadOperations"], data)
        api("PATCH", f"/appAssetLibraryImages/{img['id']}", {"data": {
            "type": "appAssetLibraryImages", "id": img["id"], "attributes": {"uploaded": True}}})
        images[f] = img["id"]
    # Apple checks each image after the upload.
    states = {}
    for _ in range(60):
        states = {i: api("GET", f"/appAssetLibraryImages/{i}")["data"]["attributes"] for i in images.values()}
        if all(a["state"] not in ("AWAITING_UPLOAD", "UPLOAD_COMPLETE") for a in states.values()):
            break
        time.sleep(5)
    bad = [f"{a['fileName']}: {a['state']} {a.get('stateDetails') or ''}" for a in states.values()
           if a["state"] != "PREPARE_FOR_SUBMISSION" or a.get("specId") not in specs]
    if bad:
        raise Fail("not accepted: " + "; ".join(bad))

    # The new ones are fine, so they take the place of the old ones.
    replaced = set()
    for loc, lid in locs.items():
        for group, fits in groups:
            old = api("GET", f"/appStoreVersionLocalizations/{lid}/placements?filter[placementType]=APP_SCREENSHOT"
                             f"&filter[placementGroup]={group}&include=image&limit=50")["data"]
            for p in old:
                image = ((p.get("relationships", {}).get("image") or {}).get("data") or {}).get("id")
                if image:
                    replaced.add(image)
                api("DELETE", f"/appAssetLibraryPlacements/{p['id']}")
            placed = [api("POST", "/appAssetLibraryPlacements", {"data": {"type": "appAssetLibraryPlacements",
                "attributes": {"placementType": "APP_SCREENSHOT", "placementGroup": group},
                "relationships": {"image": rel("appAssetLibraryImages", images[f]),
                                  "appStoreVersionLocalization": rel("appStoreVersionLocalizations", lid)}}})["data"]["id"]
                      for f in fits]
            api("POST", "/appAssetLibraryPlacementOrderingRequests", {"data": {
                "type": "appAssetLibraryPlacementOrderingRequests", "attributes": {"placementGroup": group},
                "relationships": {
                    "orderedPlacements": {"data": [{"type": "appAssetLibraryPlacements", "id": p} for p in placed]},
                    "appStoreVersionLocalization": rel("appStoreVersionLocalizations", lid)}}})
            print(f"{loc}: {len(placed)} placed in {group}")
    # Old images that no other page or released version uses any more.
    for image in replaced:
        if not api("GET", f"/appAssetLibraryImages/{image}/placements?limit=1")["data"]:
            code, _ = call("DELETE", f"/appAssetLibraryImages/{image}")
            print(f"old image {image}: " + ("deleted" if code == 204 else f"kept (HTTP {code})"))


def main():
    cfg = json.load(open(sys.argv[1]))
    shots = sys.argv[2]
    version = os.environ["VERSION"]
    app = find_app(os.environ["APP_ID"])
    print(f"App: {app['attributes']['name']} ({app['attributes']['bundleId']}), version {version}")
    content_rights(app)
    info = editable_info(app)
    categories(info, cfg)
    info_localizations(info, cfg, app)
    age_rating(info)
    price(app)
    availability(app, cfg)
    ver = editable_version(app, version)
    version_attrs(ver, version, cfg)
    version_build(app, ver, version)
    locs = version_localizations(ver, cfg)
    review(ver, cfg)
    if locs:
        screenshots(locs, shots)
        duo_screenshots(app, locs, shots)
    print()
    if problems:
        print("Not done:\n- " + "\n- ".join(problems))
        sys.exit(1)
    print("Everything is filled in. Left for you on the website: App Privacy, the review contact, then Submit.")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main()
