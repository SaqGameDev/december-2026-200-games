#!/usr/bin/env python3
"""True 1024x1024 App Store icons: re-render the vector motif at 2x
geometry (not an upscale of the 512 PNG), same motif/colours/seed as
tools/gen_assets.py make_icon. Output RGB, no alpha.

Usage: gen_icon_1024.py <repo_root> <out_dir> xyz [...]
"""
import random, sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(sys.argv[1]); OUT = Path(sys.argv[2]); GAMES = sys.argv[3:]
sys.path.insert(0, str(ROOT / "tools")); sys.path.insert(0, str(ROOT / "generator"))
import gen_assets as ga
from game_defs import GAME_DEFS

S = 2  # geometry scale vs 512 original

def make_icon_1024(path, motif, top, bot, accent, accent2, seed):
    rng = random.Random(seed)
    img = ga.gradient(1024, 1024, top, bot)
    ov = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    for r in range(230 * S, 60 * S, -14 * S):
        a = int(46 * (1 - (r / S - 60) / 170))
        d.ellipse([512 - r, 512 - r, 512 + r, 512 + r], fill=accent + (a,))
    ga.sparkles(d, 1024, 1024, rng, 40)
    sh = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse([110 * S, 432 * S, 402 * S, 468 * S],
                               fill=(0, 0, 0, 52))
    img = Image.alpha_composite(img.convert("RGBA"), ov)
    img = Image.alpha_composite(img, sh.filter(ImageFilter.GaussianBlur(9 * S)))
    d = ImageDraw.Draw(img, "RGBA")
    ga.draw_motif(d, motif, 512, 248 * S, 168 * S, accent, accent2, rng)
    img = ga.gloss(img.convert("RGB"))
    assert img.size == (1024, 1024) and img.mode == "RGB"
    img.save(path, "PNG")

OUT.mkdir(parents=True, exist_ok=True)
for xyz in GAMES:
    d = GAME_DEFS[xyz]
    c = [ga.hx(x) for x in d["colors"]]
    seed = d["audio"][0]
    make_icon_1024(OUT / f"{xyz}-1024.png", d["motif"], c[0], c[1], c[2], c[3], seed)
    print(xyz, "ok")
