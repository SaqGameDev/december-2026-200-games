#!/usr/bin/env python3
"""Stamp the iOS export preset into each game's export_presets.cfg.

Idempotent: replaces any existing [preset.N] whose platform="iOS".
Bundle ID com.msp.<xyz>, Team RK6L4883X8, min iOS 15.0, iPhone+iPad,
no capabilities (no push/Game Center/IAP/Sign in with Apple), tracking off.
Icons point at res://icon.png (512px source; Godot resizes, incl. 1024
upscale — regenerate a true 1024 icon per game before final submission
for sharpness, see IOS-PLAN.md).

Orientation: Godot 4.7.2's iOS export writes landscape-only
UISupportedInterfaceOrientations regardless of the project setting
(verified in the Gemfall Atelier pilot, 16 Dec 2026). The CI workflow
patches the exported Info.plist per game with tools/fix_orientation.py.

Usage: stamp_ios_presets.py [--root DIR] [xyz ...]   (default: all games)
"""
import argparse, re, sys
from pathlib import Path

TEAM_ID = "RK6L4883X8"

PRESET = """
[preset.{i}]

name="iOS"
platform="iOS"
runnable=true
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter=""
exclude_filter="store/*"
export_path="../../builds-ios/{xyz}.ipa"
encryption_include_filters=""
encryption_exclude_filters=""
encrypt_pck=false
encrypt_directory=false

[preset.{i}.options]

custom_template/debug=""
custom_template/release=""
application/app_store_team_id="{team}"
application/code_sign_identity_debug=""
application/code_sign_identity_release=""
application/provisioning_profile_uuid_debug=""
application/provisioning_profile_uuid_release=""
application/export_method_release=0
application/bundle_identifier="com.msp.{xyz}"
application/signature=""
application/short_version="1.0.0"
application/version="{build_version}"
application/min_ios_version="15.0"
application/targeted_device_family=2
application/export_project_only=true
capabilities/access_wifi=false
capabilities/push_notifications=false
capabilities/game_center=false
capabilities/in_app_purchase=false
capabilities/sign_in_with_apple=false
icons/iphone_120x120="res://icon.png"
icons/iphone_180x180="res://icon.png"
icons/ipad_76x76="res://icon.png"
icons/ipad_152x152="res://icon.png"
icons/ipad_167x167="res://icon.png"
icons/app_store_1024x1024="res://icon.png"
privacy/tracking_enabled=false
"""


def stamp(cfg: Path, xyz: str, build_version: str = "1.0.0") -> bool:
    text = cfg.read_text()
    # Drop any existing iOS preset sections.
    sections = re.split(r"(?m)^(?=\[preset\.\d+(?:\.options)?\])", text)
    kept, max_i = [], -1
    drop = False
    for s in sections:
        m = re.match(r"\[preset\.(\d+)(\.options)?\]", s)
        if m:
            max_i = max(max_i, int(m.group(1)))
            if not m.group(2):
                drop = 'platform="iOS"' in s
            if drop:
                continue
        kept.append(s)
    new = "".join(kept).rstrip() + "\n" + PRESET.format(
        i=max_i + 1, xyz=xyz, team=TEAM_ID, build_version=build_version)
    if new == text:
        return False
    cfg.write_text(new)
    return True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=str(Path(__file__).resolve().parent.parent / "repo"))
    ap.add_argument("--build-version", default="1.0.0", help="CFBundleVersion; bump for re-uploads (Bakery Empire Idle must exceed 10)")
    ap.add_argument("games", nargs="*")
    a = ap.parse_args()
    games = sorted((Path(a.root) / "games").iterdir())
    if a.games:
        games = [g for g in games if g.name.split("-", 1)[1] in a.games]
    changed = 0
    for g in games:
        xyz = g.name.split("-", 1)[1]
        changed += stamp(g / "export_presets.cfg", xyz, a.build_version)
    print(f"iOS preset stamped: {changed}/{len(games)} games updated")


if __name__ == "__main__":
    main()
