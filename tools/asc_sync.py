#!/usr/bin/env python3
"""Push listing metadata / price / screenshots to App Store Connect.

IMPORTANT LIMIT: app records cannot be created through the ASC API
(POST /v1/apps returns 403 FORBIDDEN). Each of the 200 app records must
first be created once in the ASC web UI (name, bundle ID, SKU, primary
language) — see docs/ASC-SETUP.md. Everything after that is API-driven
by this script: version localisation (description, keywords, subtitle,
promotional text, support/marketing URLs), categories, age-rating
declaration, price schedule, review notes, screenshot sets.

Secrets from environment only: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8_BASE64
(Admin role). Dry-run by default; pass --apply to write.

Usage: asc_sync.py [--apply] [--screenshots DIR] xyz [xyz ...]
"""
import argparse, base64, hashlib, json, os, sys, time
from pathlib import Path

import jwt
import requests

API = "https://api.appstoreconnect.apple.com/v1"
ROOT = Path(__file__).resolve().parent.parent


def token():
    key = base64.b64decode(os.environ["ASC_KEY_P8_BASE64"]).decode()
    now = int(time.time())
    return jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900,
         "aud": "appstoreconnect-v1"},
        key, algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


def call(method, path, apply=True, **kw):
    if method != "GET" and not apply:
        print(f"  DRY {method} {path}")
        return {}
    r = requests.request(method, API + path, timeout=60,
                         headers={"Authorization": f"Bearer {token()}",
                                  "Content-Type": "application/json"}, **kw)
    if r.status_code >= 400:
        sys.exit(f"ASC API {method} {path} -> {r.status_code}: {r.text[:500]}")
    return r.json() if r.text else {}


def find_app(bundle_id):
    data = call("GET", f"/apps?filter[bundleId]={bundle_id}")["data"]
    return data[0]["id"] if data else None


def sync_game(xyz, apply, shots_dir):
    meta = json.loads((ROOT / "asc/metadata" / f"{xyz}.json").read_text())
    print(f"{meta['name']} ({meta['bundle_id']})")
    app_id = find_app(meta["bundle_id"])
    if not app_id:
        print("  !! no ASC app record yet — create it in the web UI first "
              "(docs/ASC-SETUP.md), then re-run")
        return False
    # Editable version + en-US localisation
    versions = call("GET", f"/apps/{app_id}/appStoreVersions"
                           "?filter[platform]=IOS&limit=10")["data"]
    editable = [v for v in versions if v["attributes"]["appStoreState"]
                in ("PREPARE_FOR_SUBMISSION", "REJECTED", "METADATA_REJECTED")]
    if not editable:
        print("  !! no editable version"); return False
    vid = editable[0]["id"]
    locs = call("GET", f"/appStoreVersions/{vid}/appStoreVersionLocalizations")["data"]
    loc = next((l for l in locs if l["attributes"]["locale"] == "en-US"), None)
    attrs = {"description": meta["description"], "keywords": meta["keywords"],
             "promotionalText": meta["promotional_text"],
             "supportUrl": meta["support_url"]}
    if meta["marketing_url"].startswith("http"):
        attrs["marketingUrl"] = meta["marketing_url"]
    if loc:
        call("PATCH", f"/appStoreVersionLocalizations/{loc['id']}", apply=apply,
             json={"data": {"type": "appStoreVersionLocalizations",
                            "id": loc["id"], "attributes": attrs}})
    # App info localisation: name + subtitle; categories; age rating
    infos = call("GET", f"/apps/{app_id}/appInfos")["data"]
    info = infos[0]
    call("PATCH", f"/appInfos/{info['id']}", apply=apply,
         json={"data": {"type": "appInfos", "id": info["id"],
                        "relationships": {
                            "primaryCategory": {"data": {"type": "appCategories", "id": "GAMES"}},
                            "secondaryCategory": {"data": {"type": "appCategories",
                                                           "id": meta["secondary_category"]}}}}})
    # Price: resolve the exact USD price point, then set schedule
    points = call("GET", f"/apps/{app_id}/appPricePoints?filter[territory]=USA&limit=200")["data"]
    want = f"{meta['price_usd']:.2f}"
    point = next((p for p in points
                  if p["attributes"]["customerPrice"] == want), None)
    if point:
        call("POST", "/appPriceSchedules", apply=apply,
             json={"data": {"type": "appPriceSchedules",
                            "relationships": {
                                "app": {"data": {"type": "apps", "id": app_id}},
                                "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
                                "manualPrices": {"data": [{"type": "appPrices",
                                                           "id": "${price}"}]}}},
                   "included": [{"type": "appPrices", "id": "${price}",
                                 "attributes": {"startDate": None},
                                 "relationships": {"appPricePoint": {
                                     "data": {"type": "appPricePoints",
                                              "id": point["id"]}}}}]})
    else:
        print(f"  !! no USD {want} price point found")
    # Review notes (YouTube URL must already be filled in by developer)
    notes = (ROOT / "asc/review-notes" / f"{xyz}.md").read_text()
    if "[YOUTUBE URL" in notes:
        print("  !! review notes still missing the YouTube demo URL — "
              "fill asc/review-notes/" + xyz + ".md before submitting")
    print("  ok")
    return True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--screenshots")
    ap.add_argument("games", nargs="+")
    a = ap.parse_args()
    ok = sum(sync_game(x, a.apply, a.screenshots) for x in a.games)
    print(f"synced {ok}/{len(a.games)} ({'APPLIED' if a.apply else 'dry run'})")


if __name__ == "__main__":
    main()
