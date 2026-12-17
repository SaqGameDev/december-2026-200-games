#!/usr/bin/env python3
"""Ensure bundle ID + App Store provisioning profile via the ASC API.

Reads secrets from environment only (never files in the repo):
  ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8_BASE64
Needs an Admin-role ASC API key (bundle ID + profile creation).
Idempotent: reuses an existing bundle ID and an ACTIVE manual
IOS_APP_STORE profile for it (Xcode-managed "iOS Team ..." profiles
are skipped); creates what's missing. Writes the .mobileprovision
to --out. The distribution certificate is found by type
DISTRIBUTION (the team's shared cert); override with --cert-id.

Usage: asc_profiles.py --bundle-id com.msp.<xyz> --out profile.mobileprovision
"""
import argparse, base64, os, sys, time

import jwt
import requests

API = "https://api.appstoreconnect.apple.com/v1"


def token():
    key = base64.b64decode(os.environ["ASC_KEY_P8_BASE64"]).decode()
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900,
         "aud": "appstoreconnect-v1"},
        key, algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


def call(method, path, **kw):
    r = requests.request(method, API + path, timeout=60,
                         headers={"Authorization": f"Bearer {token()}",
                                  "Content-Type": "application/json"}, **kw)
    if r.status_code >= 400:
        sys.exit(f"ASC API {method} {path} -> {r.status_code}: {r.text[:500]}")
    return r.json() if r.text else {}


def ensure_bundle_id(bundle_id):
    data = call("GET", f"/bundleIds?filter[identifier]={bundle_id}")["data"]
    if data:
        return data[0]["id"]
    body = {"data": {"type": "bundleIds",
                     "attributes": {"identifier": bundle_id,
                                    "name": bundle_id, "platform": "IOS"}}}
    return call("POST", "/bundleIds", json=body)["data"]["id"]


def distribution_cert_id():
    data = call("GET", "/certificates?filter[certificateType]=DISTRIBUTION&limit=200")["data"]
    if not data:
        sys.exit("no DISTRIBUTION certificate on the team")
    return data[0]["id"]


def is_xcode_managed(name):
    # Xcode-managed profiles ("iOS Team Store Provisioning Profile: <id>",
    # "iOS Team Provisioning Profile: <id>") bundle every team cert and
    # break manual signing in CI; never reuse them.
    return name.startswith("iOS Team ") and "Provisioning Profile" in name


def ensure_profile(bundle_id, bid_id, cert_id):
    rel = call("GET", f"/bundleIds/{bid_id}/profiles?limit=200")["data"]
    manual = [p for p in rel
              if p["attributes"]["profileType"] == "IOS_APP_STORE"
              and p["attributes"]["profileState"] == "ACTIVE"
              and not is_xcode_managed(p["attributes"]["name"])]
    # Prefer our own manual profile, then any other manual profile.
    manual.sort(key=lambda p: p["attributes"]["name"] != f"{bundle_id} App Store")
    if manual:
        return manual[0]["attributes"]["profileContent"]
    body = {"data": {"type": "profiles",
                     "attributes": {"name": f"{bundle_id} App Store",
                                    "profileType": "IOS_APP_STORE"},
                     "relationships": {
                         "bundleId": {"data": {"type": "bundleIds", "id": bid_id}},
                         "certificates": {"data": [{"type": "certificates", "id": cert_id}]}}}}
    return call("POST", "/profiles", json=body)["data"]["attributes"]["profileContent"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bundle-id", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--cert-id")
    a = ap.parse_args()
    bid_id = ensure_bundle_id(a.bundle_id)
    cert_id = a.cert_id or distribution_cert_id()
    content = ensure_profile(a.bundle_id, bid_id, cert_id)
    with open(a.out, "wb") as f:
        f.write(base64.b64decode(content))
    print(f"profile ready for {a.bundle_id} (bundleId {bid_id})")


if __name__ == "__main__":
    main()
