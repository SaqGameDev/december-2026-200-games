#!/usr/bin/env python3
"""Regenerate CATALOGUE.md from catalogue_data.py + verification records."""
import json, sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from catalogue_data import CATALOGUE

def status(g):
    vf = ROOT / "games" / f"{g['n']:03d}-{g['xyz']}" / "verification.json"
    if vf.exists():
        v = json.loads(vf.read_text()).get("verdict")
        if v == "PASS":
            return "✅ Built & verified"
        return f"⚠ Built ({v})"
    batch = (g["n"] - 1) // 10 + 1
    return f"Planned (Batch {batch})"

def main():
    systems = Counter(g["system"] for g in CATALOGUE)
    prices = Counter(g["price"] for g in CATALOGUE)
    orient = Counter(g["orientation"] for g in CATALOGUE)
    done = sum(1 for g in CATALOGUE if status(g).startswith("✅"))
    lines = [
        "# Godot Mobile Games Catalogue — 200 Paid-Only Titles", "",
        "Short paid-only Godot Android games: no ads, no in-app purchases, fully offline. "
        "Package name for each game is `com.msp.<xyz>`. Prices are assigned by content depth: "
        "$0.99 small/quick-session, $1.99 medium with level progression, $2.99 larger/deeper.", "",
        "## Summary", "",
        f"- Total games: **200** across **{len(systems)}** core systems",
        f"- Built & verified: **{done} / 200**",
        f"- Portrait: **{orient['portrait']}** · Landscape: **{orient['landscape']}**",
        f"- Price tiers: $0.99 × {prices[0.99]} · $1.99 × {prices[1.99]} · $2.99 × {prices[2.99]}",
        "- Batch plan: 20 batches × 10 games, built and verified batch by batch.", "",
        "### Games per system", "",
        "| System | Games |", "|---|---|",
    ]
    for s, n in sorted(systems.items(), key=lambda kv: (-kv[1], kv[0])):
        lines.append(f"| {s} | {n} |")
    lines += ["", "## All 200 games", "",
              "| # | Name | Package | System | Twist | Theme | Orient. | Price | Status |",
              "|---|---|---|---|---|---|---|---|---|"]
    for g in CATALOGUE:
        lines.append(
            f"| {g['n']} | {g['name']} | `com.msp.{g['xyz']}` | {g['system']} | {g['twist']} "
            f"| {g['theme']} | {g['orientation']} | ${g['price']:.2f} | {status(g)} |")
    (ROOT / "CATALOGUE.md").write_text("\n".join(lines) + "\n")
    print(f"CATALOGUE.md regenerated: {done}/200 verified")

if __name__ == "__main__":
    main()
