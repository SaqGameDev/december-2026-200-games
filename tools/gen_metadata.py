#!/usr/bin/env python3
"""Generate App Store Connect metadata + review notes for all 200 games.

Reads the Android catalogue + listing drafts (read-only) and writes:
  asc/metadata/<xyz>.json      one per game
  asc/review-notes/<xyz>.md    one per game (YouTube URL left blank)
  asc/metadata-index.json      summary + validation results

Honesty rules: copy comes from the existing verified listing drafts;
nothing is invented. Support/privacy/marketing URLs stay TODO.
"""
import json, re, sys
from pathlib import Path

SRC = Path.home() / "workspace/godot-200-mobile-games"
OUT = Path(__file__).resolve().parent.parent / "asc"
sys.path.insert(0, str(SRC))
from catalogue_data import CATALOGUE  # noqa: E402

# Apple Games subcategories (all exist in ASC): mapped from listing drafts.
# Age rating inputs: Apple computes the rating from the questionnaire.
# towerdefense/archery have mild cartoon violence (projectiles vs pests/
# targets) -> expect 9+. Everything else: no violence -> expect 4+.
CARTOON_VIOLENCE = {"towerdefense", "archery"}

HOW_TO = {
    "match3": "Swap neighbouring tiles to match 3 or more of a colour. Reach the level goal before moves run out.",
    "merge": "Drag matching pieces together to merge them into bigger ones. Reach the target before the board fills.",
    "platformer": "Tap left/right to move, tap jump to leap between platforms. Reach the goal and avoid hazards.",
    "towerdefense": "Tap a plot to build a tower, tap Start Wave, and stop every pest reaching the end of the path.",
    "maze": "Swipe or tap directions to move through the maze and reach the exit before time runs out.",
    "wordquiz": "Read the clue and tap letters to spell the answer before your guesses run out.",
    "snake": "Swipe to steer. Eat to grow longer; do not hit walls or yourself.",
    "brickbreaker": "Drag to move the paddle and bounce the ball to break every brick.",
    "memorypairs": "Tap cards to flip them and match every pair in as few moves as you can.",
    "bubbleshooter": "Aim and tap to shoot bubbles; match 3 or more of a colour to pop them.",
    "dodger": "Drag or tap sides to dodge incoming obstacles and survive as long as you can.",
    "racingdodge": "Tap left/right to change lane and weave through traffic without crashing.",
    "stacker": "Tap to drop each block; stack as high as you can without toppling.",
    "archery": "Drag to aim, release to loose the arrow. Hit the targets to score.",
    "golfputt": "Drag back to set power and direction, release to putt the ball into the hole.",
    "slidingpuzzle": "Tap a tile next to the empty space to slide it. Restore the pattern.",
    "fishing": "Tap to cast, wait for a bite, then tap in the green zone to reel the fish in.",
    "cookingtiming": "Tap at the right moment on the timing bar to cook each dish perfectly.",
    "reaction": "Wait for the signal, then tap as fast as you can. Early taps restart the round.",
    "rhythmtap": "Tap the notes as they cross the target line, in time with the music.",
    "logicgrid": "Tap cells to fill the grid so every row and column clue is satisfied.",
    "sorting": "Drag each item to its correct group before time runs out.",
    "pathdrawing": "Draw a path with your finger connecting the start to the goal.",
    "penaltykick": "Swipe to aim and shoot past the keeper. Score more than you miss.",
    "bowling": "Swipe to roll the ball and knock down as many pins as you can.",
    "idleclicker": "Tap to earn, spend earnings on upgrades, and grow your total.",
}


def parse_listing(xyz):
    hits = list((SRC / "games").glob(f"*-{xyz}/store/listing.md"))
    if not hits:
        return {}
    text = hits[0].read_text()
    d = {}
    m = re.search(r"Category: Games > (.+)", text)
    d["subcategory"] = m.group(1).strip() if m else "Casual"
    m = re.search(r"Tags: (.+)", text)
    d["tags"] = [t.strip() for t in m.group(1).split(",")] if m else []
    m = re.search(r"## Short description[^\n]*\n(.+)", text)
    d["short"] = m.group(1).strip() if m else ""
    m = re.search(r"## Full description\n(.*?)\n## Store assets", text, re.S)
    d["full"] = m.group(1).strip() if m else ""
    return d


SYSTEM_LABEL = {
    "match3": "Match-3 Puzzle", "merge": "Merge Puzzle", "platformer": "Platform Adventure",
    "towerdefense": "Tower Defense", "maze": "Maze Puzzle", "wordquiz": "Word Puzzle",
    "snake": "Snake Arcade", "brickbreaker": "Brick Breaker", "memorypairs": "Memory Pairs",
    "bubbleshooter": "Bubble Shooter", "dodger": "Arcade Dodger", "racingdodge": "Lane Racing",
    "stacker": "Stacking Arcade", "archery": "Archery Range", "golfputt": "Mini Golf",
    "slidingpuzzle": "Sliding Puzzle", "fishing": "Fishing Arcade",
    "cookingtiming": "Cooking Timing", "reaction": "Reaction Game",
    "rhythmtap": "Rhythm Tap", "logicgrid": "Logic Grid Puzzle",
    "sorting": "Sorting Puzzle", "pathdrawing": "Path Drawing",
    "penaltykick": "Penalty Kicks", "bowling": "Bowling Arcade",
    "idleclicker": "Idle Clicker",
}


def subtitle(short, name, system, theme):
    """ASC subtitle <=30 chars, complete phrase: '<Theme> <system label>',
    falling back to the system label alone. Never a truncated sentence."""
    label = SYSTEM_LABEL.get(system, "Puzzle Game")
    cand = f"{theme} {label}"
    if len(cand) <= 30 and theme.lower() not in label.lower():
        return cand
    return label


def keywords(tags, system, theme):
    words = []
    for t in tags + [system, theme.lower(), "offline", "no ads"]:
        t = t.strip().lower()
        if t and t not in words and t not in ("casual",):
            words.append(t)
    kw = ",".join(words)
    while len(kw) > 100:
        kw = kw.rsplit(",", 1)[0]
    return kw


def main():
    (OUT / "metadata").mkdir(parents=True, exist_ok=True)
    (OUT / "review-notes").mkdir(parents=True, exist_ok=True)
    index, problems = [], []
    for g in CATALOGUE:
        xyz, name = g["xyz"], g["name"]
        lst = parse_listing(xyz)
        if not lst.get("full"):
            problems.append(f"{xyz}: listing draft missing/unparsed")
        sub = subtitle(lst.get("short", ""), name, g["system"], g["theme"])
        kw = keywords(lst.get("tags", []), g["system"], g["theme"])
        violent = g["system"] in CARTOON_VIOLENCE
        meta = {
            "n": g["n"], "name": name, "xyz": xyz,
            "bundle_id": f"com.msp.{xyz}",
            "sku": f"msp-{xyz}-ios",
            "primary_locale": "en-US",
            "subtitle": sub,
            "keywords": kw,
            "description": lst.get("full", ""),
            "promotional_text": (lst.get("short", "")[:170]),
            "primary_category": "GAMES",
            "secondary_category": lst.get("subcategory", "Casual").upper().replace(" ", "_"),
            "orientation": g["orientation"],
            "price_usd": g["price"],
            "price_note": "Exact ASC price point resolved via API at set-price time (0.99/1.99/2.99 all exist as standard price points).",
            "age_rating_expected": "9+" if violent else "4+",
            "age_rating_inputs": {
                "cartoon_or_fantasy_violence": "mild" if violent else "none",
                "realistic_violence": "none", "sexual_content": "none",
                "profanity": "none", "gambling": "none",
                "unrestricted_web_access": False,
                "user_generated_content": False,
                "note": "Apple computes the final rating from these questionnaire answers in ASC / via API ageRatingDeclaration.",
            },
            "privacy": {
                "data_collected": "none", "tracking": False,
                "note": "Fully offline. No analytics, ads, accounts or network calls. Privacy manifest ships in the Godot export (PrivacyInfo.xcprivacy, NSPrivacyTracking=false, required-reason APIs declared by engine).",
            },
            "support_url": "TODO_USER",
            "marketing_url": "TODO_USER_OPTIONAL",
            "privacy_policy_url": "TODO_USER",
            "copyright": "2026 MR SAQLAIN PRODUCTIONS (SMC-PRIVATE) LIMITED",
            "review_notes_file": f"asc/review-notes/{xyz}.md",
        }
        if len(name) > 30: problems.append(f"{xyz}: name {len(name)}>30")
        if len(sub) > 30: problems.append(f"{xyz}: subtitle {len(sub)}>30")
        if len(kw) > 100: problems.append(f"{xyz}: keywords {len(kw)}>100")
        if len(meta["description"]) > 4000: problems.append(f"{xyz}: description >4000")
        (OUT / "metadata" / f"{xyz}.json").write_text(json.dumps(meta, indent=2, ensure_ascii=False) + "\n")

        notes = f"""# App Review notes — {name}

Demo video (recorded on iPhone 12): [YOUTUBE URL — TO BE ADDED BY DEVELOPER]

## How to play (30 seconds)
{HOW_TO.get(g['system'], 'Tap Play on the menu and follow the on-screen goal.')}

## Review information
- No account, login or sign-up anywhere. All content is available immediately.
- Fully offline: the game makes no network connections.
- Paid upfront (${g['price']:.2f}). No in-app purchases, no ads, no subscriptions.
- No data is collected or tracked. Progress is saved only on the device.
- Orientation: {g['orientation']}. Works on iPhone and iPad.
- Settings (music, sound effects, vibration, reset progress) are on the menu.
- This is one of a catalogue of small standalone games; each has its own
  mechanics, theme, art, music and levels. {g['twist']}
"""
        (OUT / "review-notes" / f"{xyz}.md").write_text(notes)
        index.append({"n": g["n"], "xyz": xyz, "name": name,
                      "bundle_id": meta["bundle_id"], "price_usd": g["price"],
                      "orientation": g["orientation"], "system": g["system"],
                      "subcategory": meta["secondary_category"],
                      "age_rating_expected": meta["age_rating_expected"]})
    (OUT / "metadata-index.json").write_text(json.dumps(
        {"count": len(index), "problems": problems, "games": index}, indent=2) + "\n")
    print(f"metadata: {len(index)} games, problems: {problems or 'none'}")


if __name__ == "__main__":
    main()
