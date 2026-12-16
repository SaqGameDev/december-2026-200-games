#!/usr/bin/env python3
"""Materialise the single-repo source tree from the Android workspace.

Copies SOURCE ONLY (no builds, keystores, caches, audit evidence):
  games/NNN-<xyz>/   project.godot, main.tscn, icon.png, scripts/, assets/,
                     audio/ (WAVs), store/listing.md + icon_512.png
  core/, games_src/, generator/, catalogue_data.py, tools/ (generators)
Audio WAVs are included (428 MB total) because they are shipped content;
they are deterministic (seeded gen_audio.py) but regenerating 200 sets in
CI would add minutes and risk drift from the verified Android builds.
Use --no-audio to stage code-only (~30 MB) and regenerate in CI instead.

Usage: sync_repo.py [--dest DIR] [--no-audio] [--dry-run]
"""
import argparse, shutil, sys
from pathlib import Path

SRC = Path.home() / "workspace/godot-200-mobile-games"
GAME_FILES = ["project.godot", "main.tscn", "icon.png", "icon.png.import",
              "export_presets.cfg"]
GAME_DIRS = ["scripts", "assets"]
STORE_FILES = ["listing.md", "icon_512.png"]
TOP_DIRS = ["core", "games_src", "generator"]
TOP_FILES = ["catalogue_data.py", "CATALOGUE.md", "POLICY-NOTES.md"]
TOOL_FILES = ["gen_audio.py", "gen_assets.py", "reshoot.py", "final_audit.py"]
SKIP = {"__pycache__", ".godot"}


def copy(src, dst, dry):
    if dry:
        return src.stat().st_size if src.is_file() else sum(
            f.stat().st_size for f in src.rglob("*") if f.is_file())
    dst.parent.mkdir(parents=True, exist_ok=True)
    if src.is_dir():
        shutil.copytree(src, dst, dirs_exist_ok=True,
                        ignore=shutil.ignore_patterns(*SKIP, "*.import.bak"))
        return sum(f.stat().st_size for f in dst.rglob("*") if f.is_file())
    shutil.copy2(src, dst)
    return dst.stat().st_size


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dest", default=str(Path(__file__).resolve().parent.parent / "repo"))
    ap.add_argument("--no-audio", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    dest, total, count = Path(a.dest), 0, 0
    for d in TOP_DIRS:
        total += copy(SRC / d, dest / d, a.dry_run); count += 1
    for f in TOP_FILES:
        total += copy(SRC / f, dest / f, a.dry_run); count += 1
    for f in TOOL_FILES:
        total += copy(SRC / "tools" / f, dest / "tools" / f, a.dry_run); count += 1
    games = sorted((SRC / "games").iterdir())
    for g in games:
        for f in GAME_FILES:
            if (g / f).exists():
                total += copy(g / f, dest / "games" / g.name / f, a.dry_run)
        for d in GAME_DIRS + ([] if a.no_audio else ["audio"]):
            if (g / d).exists():
                total += copy(g / d, dest / "games" / g.name / d, a.dry_run)
        for f in STORE_FILES:
            if (g / "store" / f).exists():
                total += copy(g / "store" / f, dest / "games" / g.name / "store" / f, a.dry_run)
        count += 1
    print(f"{'DRY RUN ' if a.dry_run else ''}staged {count} entries, "
          f"{total/1e6:.1f} MB -> {dest} (audio {'excluded' if a.no_audio else 'included'})")


if __name__ == "__main__":
    main()
