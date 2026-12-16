#!/usr/bin/env python3
"""Capture REAL App Store screenshots from the actual game.

Renders the unmodified game (its own menu + self-test bot playing) at the
exact pixel sizes Apple requires, using Godot's viewport capture — the same
honesty standard as the Android store shots. No mockups, no compositing,
no added text or frames.

Sizes (iPhone, required):
  6.9"  1320x2868 portrait / 2868x1320 landscape
  6.5"  1284x2778 portrait / 2778x1284 landscape
Apple accepts the 6.9" set alone and scales it for smaller devices;
capturing both is belt-and-braces. iPad 13" (2064x2752) only needed if
the app is iPad-optimised in ASC; our build is universal (1,2) so ASC
will ask for iPad shots too — capture with --ipad.

Runs on Linux under xvfb (this server) or in CI. The macOS simulator
alternative (xcrun simctl io screenshot) needs an x86_64 simulator build
under Rosetta on Apple-silicon runners and a booted simulator per game —
slower and flakier; Godot-render capture shows the identical game frames.

Usage: capture_screenshots.py [--root DIR] [--out DIR] [--ipad] xyz [...]
Output: <out>/<xyz>/iphone69/shot_*.png, iphone65/, ipad13/
"""
import argparse, shutil, subprocess, sys
from pathlib import Path

SIZES = {"iphone69": (1320, 2868), "iphone65": (1284, 2778),
         "ipad13": (2064, 2752)}


def capture(game_dir, out_dir, w, h, godot):
    out_dir.mkdir(parents=True, exist_ok=True)
    subprocess.run([godot, "--headless", "--path", str(game_dir), "--import"],
                   capture_output=True, timeout=300)
    cmd = ["xvfb-run", "-a", "-s", f"-screen 0 {w}x{h}x24", godot,
           "--path", str(game_dir), "--resolution", f"{w}x{h}",
           "--", f"--shots={out_dir.resolve()}"]
    p = subprocess.run(cmd, capture_output=True, text=True, timeout=600)
    shots = sorted(out_dir.glob("shot_*.png"))
    if "SHOTS DONE" not in p.stdout or len(shots) < 4:
        raise RuntimeError(f"capture failed rc={p.returncode}: "
                           f"{[l for l in p.stdout.splitlines() if l.strip()][-4:]}")
    return shots


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=str(Path(__file__).resolve().parent.parent / "repo"))
    ap.add_argument("--out", default=str(Path(__file__).resolve().parent.parent / "asc/screenshots"))
    ap.add_argument("--godot", default=str(Path.home() / "bin/godot"))
    ap.add_argument("--ipad", action="store_true")
    ap.add_argument("games", nargs="+")
    a = ap.parse_args()
    sys.path.insert(0, a.root)
    from catalogue_data import CATALOGUE
    by_xyz = {g["xyz"]: g for g in CATALOGUE}
    for xyz in a.games:
        g = by_xyz[xyz]
        game_dir = Path(a.root) / "games" / f"{g['n']:03d}-{xyz}"
        # Fresh save profile so shots show level 1, no inherited best score.
        shutil.rmtree(Path.home() / ".local/share/godot/app_userdata" / g["name"],
                      ignore_errors=True)
        for label, (w, h) in SIZES.items():
            if label == "ipad13" and not a.ipad:
                continue
            if g["orientation"] == "landscape":
                w, h = h, w
            shots = capture(game_dir, Path(a.out) / xyz / label, w, h, a.godot)
            print(f"{xyz} {label} {w}x{h}: {len(shots)} shots")


if __name__ == "__main__":
    main()
