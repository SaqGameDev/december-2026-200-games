#!/usr/bin/env python3
"""Resolve a workflow games input to a build matrix (JSON on stdout).

Input: all | wave1..wave20 | xyz,xyz,...
wave1 = curated Wave-1 ten (#1,20,85,10,44,62,30,15,27,100, listed on ASC);
waves 2-20 = remaining 190 in catalogue order, 10 per wave.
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
        wave1_n = [1, 20, 85, 10, 44, 62, 30, 15, 27, 100]
        by_n = {g["n"]: g for g in CATALOGUE}
        if w == 1:
            games = [by_n[n] for n in wave1_n]
        else:
            rest = [g for g in CATALOGUE if g["n"] not in wave1_n]
            games = rest[(w - 2) * 10: (w - 1) * 10]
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
