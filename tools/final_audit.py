#!/usr/bin/env python3
"""Final audit for the 200 paid Godot Android games.

Aggregates every games/NNN-<xyz>/verification.json, counts artefacts,
checks package uniqueness/format, SDK/permission records, price /
orientation / system distribution, and scans workspace text files for
the keystore password (read from KS_PASS env; value never printed).
Prints a JSON summary to stdout.
"""
import json, os, re, sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from catalogue_data import CATALOGUE

out = {}
games = sorted((ROOT / "games").glob("[0-9][0-9][0-9]-*"))
out["game_dirs"] = len(games)

records, anomalies = [], []
for d in games:
    vj = d / "verification.json"
    if not vj.exists():
        anomalies.append(f"{d.name}: missing verification.json")
        continue
    try:
        records.append(json.loads(vj.read_text()))
    except Exception as e:
        anomalies.append(f"{d.name}: unreadable verification.json ({e})")
out["verification_records"] = len(records)
out["verdicts"] = dict(Counter(r.get("verdict") for r in records))

for r in records:
    n, xyz = r.get("n"), r.get("xyz")
    if r.get("verdict") != "PASS":
        anomalies.append(f"#{n} {xyz}: verdict {r.get('verdict')}")
    if r.get("package") != f"com.msp.{xyz}":
        anomalies.append(f"#{n} {xyz}: package {r.get('package')}")
    apk = r.get("apk", {})
    if apk.get("target_sdk") != 36 or apk.get("min_sdk") != 24:
        anomalies.append(f"#{n} {xyz}: sdk min={apk.get('min_sdk')} target={apk.get('target_sdk')}")
    if apk.get("permissions") != ["android.permission.VIBRATE"]:
        anomalies.append(f"#{n} {xyz}: permissions {apk.get('permissions')}")
    if apk.get("native_code") != ["arm64-v8a"]:
        anomalies.append(f"#{n} {xyz}: native_code {apk.get('native_code')}")
    if apk.get("apksigner_rc") != 0:
        anomalies.append(f"#{n} {xyz}: apksigner_rc {apk.get('apksigner_rc')}")
    aab = r.get("aab", {})
    if aab.get("jarsigner_rc") != 0 or aab.get("native_libs") != ["arm64-v8a"]:
        anomalies.append(f"#{n} {xyz}: aab jarsigner_rc={aab.get('jarsigner_rc')} libs={aab.get('native_libs')}")
    chk = r.get("checks", {})
    if chk.get("import", {}).get("rc") != 0 or chk.get("import", {}).get("errors"):
        anomalies.append(f"#{n} {xyz}: import rc/errors {chk.get('import')}")
    st = chk.get("selftest", {})
    if st.get("rc") != 0 or "SELFTEST PASS" not in str(st.get("result", "")):
        anomalies.append(f"#{n} {xyz}: selftest {st.get('result')}")
    shots = chk.get("screenshots", {}).get("files", [])
    if len(shots) != 4:
        anomalies.append(f"#{n} {xyz}: {len(shots)} screenshots")
    sa = chk.get("store_assets", {})
    if sa.get("icon_512.png", {}).get("size") != "512x512" or \
       sa.get("feature_1024x500.png", {}).get("size") != "1024x500":
        anomalies.append(f"#{n} {xyz}: store asset sizes {sa}")
    if len(chk.get("audio_files", [])) != 13:
        anomalies.append(f"#{n} {xyz}: {len(chk.get('audio_files', []))} audio files")
out["anomalies"] = anomalies

pkgs = [r["package"] for r in records]
out["unique_packages"] = len(set(pkgs))
out["all_packages_com_msp"] = all(re.fullmatch(r"com\.msp\.[a-z0-9]+", p) for p in pkgs)

builds = ROOT / "builds"
out["aabs"] = len(list(builds.glob("*.aab")))
out["apks"] = len(list(builds.glob("*.apk")))
out["keystores"] = len(list((ROOT / "keystores").glob("*.keystore")))
out["icons"] = len(list((ROOT / "games").glob("*/store/icon_512.png")))
out["features"] = len(list((ROOT / "games").glob("*/store/feature_1024x500.png")))
out["listings"] = len(list((ROOT / "games").glob("*/store/listing.md")))
out["screenshots"] = len(list((ROOT / "games").glob("*/store/screenshot_*.png")))
out["verification_mds"] = len(list((ROOT / "games").glob("*/VERIFICATION.md")))

prices = Counter()
for g in CATALOGUE:
    prices[g["price"]] += 1
out["catalogue_games"] = len(CATALOGUE)
out["price_counts"] = {f"${k:.2f}": v for k, v in sorted(prices.items())}
out["catalogue_value_usd"] = round(sum(k * v for k, v in prices.items()), 2)
out["orientations"] = dict(Counter(g["orientation"] for g in CATALOGUE))
out["systems"] = dict(Counter(g["system"] for g in CATALOGUE).most_common())

def du(p):
    total = 0
    for f in p.rglob("*"):
        if f.is_file():
            total += f.stat().st_size
    return total

out["disk_bytes"] = {name: du(ROOT / name) for name in
                     ["builds", "games", "keystores", "games_src"] if (ROOT / name).exists()}
out["disk_total_bytes"] = du(ROOT)
out["aab_bytes_range"] = [min(r["aab"]["bytes"] for r in records),
                          max(r["aab"]["bytes"] for r in records)] if records else None
out["apk_bytes_range"] = [min(r["apk"]["bytes"] for r in records),
                          max(r["apk"]["bytes"] for r in records)] if records else None
peaks = []
for r in records:
    m = re.search(r"peak_score=(\d+)", str(r.get("checks", {}).get("selftest", {}).get("result", "")))
    if m:
        peaks.append(int(m.group(1)))
out["selftest_peak_zero_count"] = sum(1 for p in peaks if p == 0)

# Password scan: text files only, skip binaries/builds/keystores/caches.
pw = os.environ.get("KS_PASS", "")
hits = []
substring_hits = []
if pw:
    skip_dirs = {"builds", "keystores", "__pycache__", ".godot", "backups"}
    text_ext = {".md", ".py", ".gd", ".txt", ".json", ".cfg", ".tscn", ".csv", ".godot", ".import", ""}
    for f in ROOT.rglob("*"):
        if not f.is_file() or any(part in skip_dirs for part in f.parts):
            continue
        if f.suffix.lower() not in text_ext:
            continue
        try:
            body = f.read_text(errors="ignore")
            if re.search(r"(?<![A-Za-z0-9])" + re.escape(pw) + r"(?![A-Za-z0-9])", body):
                hits.append(str(f.relative_to(ROOT)))
            elif pw in body:
                substring_hits.append(str(f.relative_to(ROOT)))
        except Exception:
            pass
out["password_scan_files_with_hits"] = hits
out["password_substring_only_hits"] = substring_hits
out["password_scan_ran"] = bool(pw)

print(json.dumps(out, indent=2))
