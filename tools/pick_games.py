#!/usr/bin/env python3
"""Resolve a workflow games input to a build matrix (JSON on stdout).

Input: all | wave1..wave20 (catalogue order, 10 per wave) | xyz,xyz,...
Output: include=[{"n":1,"xyz":"...","dir":"001-...","proj":"GemfallAtelier",
                   "orientation":"portrait"}, ...]  (for $GITHUB_OUTPUT)
"""
import json, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from catalogue_data import CATALOGUE  # noqa: E402


def proj_name(name):
    return re.sub(r"[^A-Za-z0-9]", "", name)


def main():
    arg = sys.argv[1].strip().lower()
    if arg == "all":
        games = CATALOGUE
    elif re.fullmatch(r"wave(\d+)", arg):
        w = int(arg[4:])
        games = CATALOGUE[(w - 1) * 10: w * 10]
    else:
        wanted = [s.strip() for s in arg.split(",") if s.strip()]
        by_xyz = {g["xyz"]: g for g in CATALOGUE}
        missing = [w for w in wanted if w not in by_xyz]
        if missing:
            sys.exit(f"unknown games: {missing}")
        games = [by_xyz[w] for w in wanted]
    include = [{"n": g["n"], "xyz": g["xyz"],
                "dir": f"{g['n']:03d}-{g['xyz']}",
                "proj": proj_name(g["name"]),
                "orientation": g["orientation"]} for g in games]
    print("include=" + json.dumps(include))


if __name__ == "__main__":
    main()
