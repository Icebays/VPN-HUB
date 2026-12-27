#!/usr/bin/env python3
"""Signing for TestFlight builds in CI, through the App Store Connect API.

    asc_signing.py setup   OUT   # certificate + App Store profiles into OUT
    asc_signing.py cleanup OUT   # delete what setup made

setup makes the app's bundle IDs (with their capabilities) when they are
missing, a new Apple Distribution certificate from a key made here, and
one App Store profile each for the app and its PacketTunnel extension. It
writes OUT/dist.p12, OUT/<uuid>.mobileprovision and OUT/state.json, and
prints the profile names as GitHub step outputs. With PLATFORM=mac the
profiles are the Mac App Store's (<uuid>.provisionprofile), there is a
second certificate for the installer package (OUT/installer.p12), and
the app gets a macOS version (VERSION) in App Store Connect when it has
none, or there would be nowhere to upload to. cleanup revokes the
certificates and deletes the profiles again, so a build never leaves one
behind (an account holds only a few distribution certificates). Builds
already uploaded keep working: Apple signs them again for TestFlight and
the App Store.

Environment: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY (the .p8 text, or it in
base64), APP_ID (com.icebays.vpnhub), APP_GROUP, P12_PASSWORD, NAME.
Needs PyJWT and cryptography.
"""
import base64
import json
import os
import plistlib
import sys
import time
import urllib.error
import urllib.request

import jwt
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import NameOID

API = "https://api.appstoreconnect.apple.com/v1"


def key_text():
    k = os.environ["ASC_KEY"].strip()
    if "BEGIN" not in k:
        k = base64.b64decode(k).decode()
    return k


def token():
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"].strip(), "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
        key_text(),
        algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"].strip(), "typ": "JWT"},
    )


def call(method, path, body=None):
    url = API.rsplit("/v1", 1)[0] + path if path.startswith("/v2/") else API + path
    req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body else None)
    req.add_header("Authorization", "Bearer " + token())
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return r.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw) if raw else {}
        except ValueError:
            return e.code, {"errors": [{"title": "HTTP error", "detail": raw[:300].decode(errors="replace")}]}


def must(method, path, body=None):
    code, data = call(method, path, body)
    if code not in (200, 201, 204):
        errs = "; ".join(f"{x.get('title')}: {x.get('detail')}" for x in data.get("errors", [])) or str(data)
        sys.exit(f"App Store Connect {method} {path}: HTTP {code}: {errs}")
    return data


CAPS = {
    "app": ["NETWORK_EXTENSIONS", "APP_GROUPS", "NFC_TAG_READING"],
    "tunnel": ["NETWORK_EXTENSIONS", "APP_GROUPS"],
}


def bundle_id(identifier, name, caps):
    data = must("GET", f"/bundleIds?filter[identifier]={identifier}&limit=200")
    found = [b for b in data["data"] if b["attributes"]["identifier"] == identifier]
    if found:
        bid = found[0]["id"]
    else:
        print(f"Registering bundle ID {identifier}")
        bid = must(
            "POST",
            "/bundleIds",
            {"data": {"type": "bundleIds", "attributes": {"identifier": identifier, "name": name, "platform": "IOS"}}},
        )["data"]["id"]
    have = must("GET", f"/bundleIds/{bid}/bundleIdCapabilities")
    have = {c["attributes"]["capabilityType"] for c in have["data"]}
    for cap in caps:
        if cap in have:
            continue
        print(f"Turning on {cap} for {identifier}")
        code, data = call(
            "POST",
            "/bundleIdCapabilities",
            {
                "data": {
                    "type": "bundleIdCapabilities",
                    "attributes": {"capabilityType": cap},
                    "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}}},
                }
            },
        )
        if code not in (200, 201, 409):
            print(f"::warning::Could not turn on {cap} for {identifier} (HTTP {code}): {data}")
    return bid


def profile_plist(content):
    start = content.index(b"<?xml")
    end = content.index(b"</plist>") + len(b"</plist>")
    return plistlib.loads(content[start:end])


def mac_version(app, version):
    """TestFlight takes Mac builds once the app has a macOS version."""
    have = must("GET", f"/apps/{app}/appStoreVersions?filter[platform]=MAC_OS&limit=1")["data"]
    if have:
        return
    print(f"Adding macOS to the app in App Store Connect (version {version})")
    must(
        "POST",
        "/appStoreVersions",
        {
            "data": {
                "type": "appStoreVersions",
                "attributes": {"platform": "MAC_OS", "versionString": version},
                "relationships": {"app": {"data": {"type": "apps", "id": app}}},
            }
        },
    )


def certificate(out, state, kind, file):
    """A new certificate with a key made here, into OUT/file; its ID."""
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    csr = (
        x509.CertificateSigningRequestBuilder()
        .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "VPN-HUB CI")]))
        .sign(key, hashes.SHA256())
    )
    code, data = call(
        "POST",
        "/certificates",
        {
            "data": {
                "type": "certificates",
                "attributes": {
                    "certificateType": kind,
                    "csrContent": csr.public_bytes(serialization.Encoding.PEM).decode(),
                },
            }
        },
    )
    if code not in (200, 201):
        errs = "; ".join(f"{x.get('title')}: {x.get('detail')}" for x in data.get("errors", []))
        sys.exit(
            f"Could not make a {kind} certificate (HTTP {code}): {errs}\n"
            "If the account already has the most certificates of this kind it may hold, revoke an "
            "unused one at developer.apple.com > Certificates and run this again."
        )
    cert_id = data["data"]["id"]
    state["certificates"].append(cert_id)
    json.dump(state, open(os.path.join(out, "state.json"), "w"))
    cert = x509.load_der_x509_certificate(base64.b64decode(data["data"]["attributes"]["certificateContent"]))

    password = os.environ["P12_PASSWORD"].encode()
    enc = (
        serialization.PrivateFormat.PKCS12.encryption_builder()
        .kdf_rounds(50000)
        .key_cert_algorithm(pkcs12.PBES.PBESv1SHA1And3KeyTripleDESCBC)
        .hmac_hash(hashes.SHA1())
        .build(password)
    )
    with open(os.path.join(out, file), "wb") as f:
        f.write(pkcs12.serialize_key_and_certificates(b"VPN-HUB CI", key, cert, None, enc))
    return cert_id


def setup(out):
    os.makedirs(out, exist_ok=True)
    app_id = os.environ["APP_ID"]
    group = os.environ["APP_GROUP"]
    name = os.environ["NAME"]
    state = {"profiles": [], "certificates": []}

    ids = {
        "app": bundle_id(app_id, "VPN-HUB", CAPS["app"]),
        "tunnel": bundle_id(app_id + ".PacketTunnel", "VPN-HUB PacketTunnel", CAPS["tunnel"]),
    }

    apps = must("GET", f"/apps?filter[bundleId]={app_id}")["data"]
    if not [x for x in apps if x["attributes"]["bundleId"] == app_id]:
        sys.exit(
            f"There is no app for {app_id} in App Store Connect yet, so there is nowhere to upload to.\n"
            f"At appstoreconnect.apple.com > Apps > + > New App, pick iOS and the bundle ID {app_id}, then run this again."
        )

    mac = os.environ.get("PLATFORM") == "mac"
    if mac:
        mac_version([x for x in apps if x["attributes"]["bundleId"] == app_id][0]["id"], os.environ["VERSION"])
    cert_id = certificate(out, state, "DISTRIBUTION", "dist.p12")
    if mac:
        certificate(out, state, "MAC_INSTALLER_DISTRIBUTION", "installer.p12")

    outputs = {}
    for part, bid in ids.items():
        pname = f"{name} {part}"
        prof = must(
            "POST",
            "/profiles",
            {
                "data": {
                    "type": "profiles",
                    "attributes": {"name": pname, "profileType": "MAC_APP_STORE" if mac else "IOS_APP_STORE"},
                    "relationships": {
                        "bundleId": {"data": {"type": "bundleIds", "id": bid}},
                        "certificates": {"data": [{"type": "certificates", "id": cert_id}]},
                    },
                }
            },
        )["data"]
        state["profiles"].append(prof["id"])
        json.dump(state, open(os.path.join(out, "state.json"), "w"))
        content = base64.b64decode(prof["attributes"]["profileContent"])
        info = profile_plist(content)
        groups = info.get("Entitlements", {}).get("com.apple.security.application-groups", [])
        # A Mac group starts with the team's ID and needs no registration.
        if not mac and group not in groups:
            sys.exit(
                f"The App Store profile for {part} does not include the App Group {group} "
                f"(it has: {groups or 'none'}).\n"
                f"At developer.apple.com > Identifiers, make the App Group {group}, then open "
                f"{app_id} and {app_id}.PacketTunnel, tick App Groups > Configure > {group}, and save."
            )
        with open(os.path.join(out, info["UUID"] + (".provisionprofile" if mac else ".mobileprovision")), "wb") as f:
            f.write(content)
        outputs[f"{part}_profile"] = pname
        outputs["team"] = info["TeamIdentifier"][0]
        print(f"Made profile {pname!r} ({info['UUID']})")

    if os.environ.get("TEAM_ID", "").strip() not in ("", outputs["team"]):
        print("::warning::The APPLE_TEAM_ID secret is not the team of this API key; using the key's team.")
    with open(os.environ.get("GITHUB_OUTPUT", os.devnull), "a") as f:
        for k, v in outputs.items():
            f.write(f"{k}={v}\n")


def cleanup(out):
    try:
        state = json.load(open(os.path.join(out, "state.json")))
    except FileNotFoundError:
        return
    for pid in state.get("profiles", []):
        code, _ = call("DELETE", f"/profiles/{pid}")
        print(f"Deleted profile {pid}: HTTP {code}")
    for cid in state.get("certificates", []):
        code, _ = call("DELETE", f"/certificates/{cid}")
        print(f"Revoked certificate {cid}: HTTP {code}")


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("setup", "cleanup"):
        sys.exit(__doc__)
    {"setup": setup, "cleanup": cleanup}[sys.argv[1]](sys.argv[2])
