#!/usr/bin/env python3
"""Re-shoot store gameplay screenshots with livelier pacing (Patch Pass 3).

Core's built-in --shots= captures game1 after only 12 bot steps, so many
store shots are near-empty (audit visual-*.md "sparse" MINOR rows). This tool
instead runs the game's own selftest bot much longer in a TEMP project copy
(syncing current games_src/<xyz>.gd + core/core.gd over the shipped copy),
captures candidate frames at intervals during real gameplay, scores them for
liveliness, and picks an early-mid frame for screenshot_2_game1.png and a
later frame for screenshot_3_game2.png.

Real gameplay only: frames come from the unmodified game + its own bot
(selftest_step). The only temp-copy changes are a wrapper main.gd that drives
the bot/capture loop, a fixed RNG seed, and first_play_hint off (so the
first-run hint pill does not cover the action). Menu/pause shots are never
touched. Dimensions are verified against the current store shots.

Usage:
  reshoot.py [--out DIR] [--steps N] [--every N] [--seed N] GAME...
  reshoot.py --apply GAME...     # write picks into games/NNN-*/store/

GAME is a catalogue number (7) or xyz slug (starlanedodger).
Default --out is patch-audit/patch3/reshoot-test/<NNN-xyz>/ and store shots
are NOT overwritten unless --apply is given explicitly.
"""
import argparse
import json
import math
import os
import shutil
import subprocess
import sys
from collections import Counter
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from catalogue_data import CATALOGUE  # noqa: E402

GODOT = os.path.expanduser("~/bin/godot")

WRAPPER = '''# Temp-copy wrapper injected by tools/reshoot.py (never shipped).
# Drives the game's own selftest bot and captures candidate gameplay frames.
extends "res://scripts/game_main.gd"

func _ready() -> void:
\t_manual_tick = true
\tsuper._ready()
\tfor a in OS.get_cmdline_user_args():
\t\tif a.begins_with("--reshoot="):
\t\t\t_run_reshoot(a.trim_prefix("--reshoot="))

func _run_reshoot(spec: String) -> void:
\tvar parts := spec.split("|")
\tvar dir := parts[0]
\tvar steps := int(parts[1])
\tvar every := int(parts[2])
\tvar seed_val := int(parts[3])
\tDirAccess.make_dir_recursive_absolute(dir)
\trng.seed = seed_val
\tseed(seed_val)
\tfirst_play_hint = false
\tfor i in 14:
\t\tawait get_tree().process_frame
\tstart_game()
\tvar meta: Array = []
\tvar restarts := 0
\tfor i in steps:
\t\tif state == ST_OVER:
\t\t\trestarts += 1
\t\t\tstart_game()
\t\tif state == ST_PLAYING:
\t\t\tselftest_step(i)
\t\t\ttick_game(1.0 / 30.0)
\t\tawait get_tree().process_frame
\t\tif state == ST_PLAYING and i >= 60 and i % every == 0:
\t\t\tvar fname := "cand_%04d.png" % i
\t\t\t_capture(dir + "/" + fname)
\t\t\tmeta.append({"file": fname, "step": i, "score": score,
\t\t\t\t"level": level, "popups": popups.size(),
\t\t\t\t"particles": particles.size(), "restarts": restarts})
\tvar f := FileAccess.open(dir + "/candidates.json", FileAccess.WRITE)
\tf.store_string(JSON.stringify(meta))
\tf.close()
\tprint("RESHOOT DONE candidates=%d restarts=%d" % [meta.size(), restarts])
\tget_tree().quit(0)
'''


def find_game(token):
    for g in CATALOGUE:
        if token.isdigit() and g["n"] == int(token):
            return g
        if g["xyz"] == token:
            return g
    raise SystemExit(f"unknown game: {token}")


def make_temp_project(g):
    xyz = g["xyz"]
    src = ROOT / "games" / f"{g['n']:03d}-{xyz}"
    tmp = Path(f"/tmp/reshoot/{g['n']:03d}-{xyz}")
    shutil.rmtree(tmp, ignore_errors=True)
    tmp.mkdir(parents=True)
    for item in ("project.godot", "main.tscn", "icon.png", "scripts",
                 "assets", "audio"):
        s = src / item
        if s.is_dir():
            shutil.copytree(s, tmp / item)
        elif s.exists():
            shutil.copy(s, tmp / item)
    # Sync current source over the possibly-stale shipped copy.
    shutil.copy(ROOT / "games_src" / f"{xyz}.gd",
                tmp / "scripts/game_main.gd")
    shutil.copy(ROOT / "core/core.gd", tmp / "scripts/core.gd")
    (tmp / "scripts/main.gd").write_text(WRAPPER)
    # The wrapper is a new script; drop stale uid sidecars for main/core so
    # Godot does not complain about duplicate/mismatched UIDs in the copy.
    for uid in ("main.gd.uid",):
        p = tmp / "scripts" / uid
        if p.exists():
            p.unlink()
    # Fresh save profile (level 1, no inherited best score).
    userdata = Path.home() / ".local/share/godot/app_userdata" / g["name"]
    shutil.rmtree(userdata, ignore_errors=True)
    return tmp, userdata


def run_game(g, cand_dir, steps, every, seed):
    tmp, userdata = make_temp_project(g)
    cand_dir.mkdir(parents=True, exist_ok=True)
    portrait = g["orientation"] == "portrait"
    screen = "800x1400x24" if portrait else "1400x800x24"
    try:
        p = subprocess.run([GODOT, "--headless", "--path", str(tmp),
                            "--import"], capture_output=True, text=True,
                           timeout=300)
        errs = [ln for ln in p.stdout.splitlines()
                if "SCRIPT ERROR" in ln]
        if errs:
            raise RuntimeError(f"import script errors: {errs[:3]}")
        spec = f"{cand_dir.resolve()}|{steps}|{every}|{seed}"
        p = subprocess.run(
            ["xvfb-run", "-a", "-s", f"-screen 0 {screen}", GODOT,
             "--path", str(tmp), "--", f"--reshoot={spec}"],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
            timeout=600)
        tail = [ln for ln in p.stdout.splitlines() if ln.strip()][-6:]
        if "RESHOOT DONE" not in p.stdout:
            raise RuntimeError(f"reshoot run failed rc={p.returncode}: {tail}")
        print("  " + tail[-1])
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
        shutil.rmtree(userdata, ignore_errors=True)


def liveliness(path, meta):
    """Score a frame: colour variance, non-background share, saturated
    share, edge/detail density, plus popup/particle bonus. Higher = busier
    real gameplay. Very dark frames are penalised (audit 'dark' rows)."""
    with Image.open(path) as im:
        im = im.convert("RGB")
        size = im.size
        small = im.resize((180, max(1, round(180 * im.height / im.width))))
    px = list(small.getdata())
    n = len(px)
    means = [sum(c[i] for c in px) / n for i in range(3)]
    var = sum(sum((c[i] - means[i]) ** 2 for i in range(3)) / 3
              for c in px) / n
    colour_std = math.sqrt(var)
    # Background = most common coarse colour bin.
    bins = Counter((c[0] >> 4, c[1] >> 4, c[2] >> 4) for c in px)
    non_bg = 1.0 - bins.most_common(1)[0][1] / n
    saturated = sum(1 for c in px if max(c) - min(c) > 60) / n
    w, h = small.size
    edges = 0
    total = 0
    for y in range(h):
        row = y * w
        for x in range(w - 1):
            a, b = px[row + x], px[row + x + 1]
            if abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2]) > 90:
                edges += 1
            total += 1
    edge_share = edges / max(1, total)
    luminance = 0.299 * means[0] + 0.587 * means[1] + 0.114 * means[2]
    dark_penalty = max(0.0, (28.0 - luminance)) * 0.02
    popup_bonus = min(meta.get("popups", 0), 4) * 0.03
    particle_bonus = min(meta.get("particles", 0), 60) / 60.0 * 0.05
    score = (2.2 * non_bg + 1.4 * saturated + 2.0 * edge_share
             + colour_std / 90.0 + popup_bonus + particle_bonus
             - dark_penalty)
    return {
        "score": round(score, 4),
        "non_bg_share": round(non_bg, 4),
        "saturated_share": round(saturated, 4),
        "edge_share": round(edge_share, 4),
        "colour_std": round(colour_std, 1),
        "luminance": round(luminance, 1),
        "size": f"{size[0]}x{size[1]}",
    }


def pick_pair(cands, steps):
    """game1 early-mid, game2 >=150 steps later; jointly maximise liveliness
    preferring a pair with visible progression (same run segment, game2
    score >= game1 score) so the two store shots do not read backwards."""
    early = [c for c in cands if 90 <= c["step"] <= max(120, steps * 45 // 100)]
    if not early:
        early = cands[:max(1, len(cands) // 2)]
    best = None
    for a in early:
        for b in cands:
            if b["step"] < a["step"] + 150:
                continue
            progression = (b.get("restarts", 0) == a.get("restarts", 0)
                           and b["score"] >= a["score"]
                           and b["level"] >= a["level"])
            # Bonus, not a hard rule: a bot that dies/restarts often
            # (endless dodgers) may have no lively same-segment pair.
            key = (a["liveliness"]["score"] + b["liveliness"]["score"]
                   + (0.12 if progression else 0.0))
            if best is None or key > best[0]:
                best = (key, a, b)
    if best is None:  # very short run: two liveliest distinct frames
        ranked = sorted(cands, key=lambda c: -c["liveliness"]["score"])
        a, b = sorted(ranked[:2], key=lambda c: c["step"])
        return a, b
    return best[1], best[2]


def reshoot(g, out_root, steps, every, seed, apply, repick=False):
    label = f"{g['n']:03d}-{g['xyz']}"
    out = out_root / label
    cand_dir = out / "candidates"
    out.mkdir(parents=True, exist_ok=True)
    print(f"=== #{g['n']} {g['name']} ({g['orientation']}) ===")
    if repick:
        # Re-pick from previously captured candidates (no Godot run).
        meta = json.loads((cand_dir / "candidates.json").read_text())
        steps = max(c["step"] for c in meta) + every
    else:
        if cand_dir.exists():
            shutil.rmtree(cand_dir)
        run_game(g, cand_dir, steps, every, seed)
        meta = json.loads((cand_dir / "candidates.json").read_text())
    if len(meta) < 2:
        raise RuntimeError(f"only {len(meta)} candidates captured")
    for m in meta:
        m["liveliness"] = liveliness(cand_dir / m["file"], m)
    game1, game2 = pick_pair(meta, steps)
    store = ROOT / "games" / label / "store"
    picks = {"screenshot_2_game1.png": game1,
             "screenshot_3_game2.png": game2}
    for fname, cand in picks.items():
        # Same dimensions as the current store shot, or refuse.
        with Image.open(store / fname) as cur:
            want = cur.size
        with Image.open(cand_dir / cand["file"]) as got:
            if got.size != want:
                raise RuntimeError(
                    f"{fname}: candidate {got.size} != store {want}")
        dest = (store if apply else out) / fname
        shutil.copy(cand_dir / cand["file"], dest)
        print(f"  {fname} <- step {cand['step']} score={cand['score']} "
              f"level={cand['level']} popups={cand['popups']} "
              f"liveliness={cand['liveliness']['score']} -> {dest}")
    report = {"game": label, "name": g["name"], "seed": seed,
              "steps": steps, "every": every, "applied": apply,
              "picks": {k: v for k, v in picks.items()},
              "candidates": meta}
    (out / "scores.json").write_text(json.dumps(report, indent=1))
    return report


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("games", nargs="+", help="catalogue numbers or xyz slugs")
    ap.add_argument("--out", default=str(
        ROOT / "patch-audit/patch3/reshoot-test"))
    ap.add_argument("--steps", type=int, default=900,
                    help="bot steps at 1/30s (default 900 = 30s of play)")
    ap.add_argument("--every", type=int, default=30,
                    help="capture a candidate every N steps")
    ap.add_argument("--seed", type=int, default=20261214)
    ap.add_argument("--repick", action="store_true",
                    help="re-pick from saved candidates under --out "
                         "(no Godot run)")
    ap.add_argument("--apply", action="store_true",
                    help="overwrite store screenshot_2/3 (default: test "
                         "output only, store untouched)")
    args = ap.parse_args()
    for token in args.games:
        reshoot(find_game(token), Path(args.out), args.steps, args.every,
                args.seed, args.apply, repick=args.repick)


if __name__ == "__main__":
    main()
