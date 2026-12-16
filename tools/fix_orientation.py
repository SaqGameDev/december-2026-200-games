#!/usr/bin/env python3
"""Patch UISupportedInterfaceOrientations in a Godot-exported iOS project.

Godot 4.7.2 exports landscape-only orientations even for portrait games
(pilot-verified 16 Dec 2026). Run after the Godot export, before xcodebuild:
  fix_orientation.py <export_dir> <portrait|landscape>
"""
import plistlib, sys
from pathlib import Path

PORTRAIT = ["UIInterfaceOrientationPortrait"]
LANDSCAPE = ["UIInterfaceOrientationLandscapeLeft",
             "UIInterfaceOrientationLandscapeRight"]


def main():
    export_dir, orientation = Path(sys.argv[1]), sys.argv[2]
    values = PORTRAIT if orientation == "portrait" else LANDSCAPE
    patched = 0
    for plist in export_dir.rglob("*-Info.plist"):
        data = plistlib.loads(plist.read_bytes())
        data["UISupportedInterfaceOrientations"] = values
        data["UISupportedInterfaceOrientations~ipad"] = values
        plist.write_bytes(plistlib.dumps(data))
        patched += 1
        print(f"patched {plist}")
    if not patched:
        sys.exit("no *-Info.plist found under " + str(export_dir))


if __name__ == "__main__":
    main()
