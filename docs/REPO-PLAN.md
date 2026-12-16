# Repo plan — one private repo for all 200 games

## Why one repo

One catalogue, one core framework, one CI pipeline. 200 repos would mean
200 secret sets and 200 workflow copies. Matrix builds select games by
input (`all` / `waveN` / xyz list), so one repo builds anything.

## Contents and size (dry-run measured 16 Dec 2026)

| Part | Size | Notes |
|---|---|---|
| games/ (200 projects, source+assets+audio) | ~455 MB | WAVs ≈137 MB |
| core/ + games_src/ + generator/ + tools/ | ~11 MB | |
| asc/ metadata + review notes | ~2 MB | 200 JSON + 200 MD |
| .github/, docs/ | <1 MB | |
| **Total** | **≈474 MB** | 337 MB without audio |

Excluded: builds/ (11 GB Android AAB/APK), keystores/, patch-audit/,
backups/, android/ Gradle trees, `.godot/` caches, store screenshots
(regenerated), feature graphics (Play-only). `.gitignore` enforces the
secret/build exclusions.

Git LFS optional for `*.wav`/`assets/*.png`; plain git is fine at 474 MB
and simpler in CI (no LFS bandwidth quota). Decide before first push —
converting later rewrites history.

## Creation steps (NOT done in this prep run — user approval first)

1. User approves repo name (suggest `msp-200-games`, private, owner
   saqlainmuse1-art) and the public-window procedure.
2. `tools/sync_repo.py` materialises `repo/`; copy in `tools/ asc/ docs/
   .github/ .gitignore README.md` from this staging dir.
3. `tools/stamp_ios_presets.py --root repo` adds the iOS preset to all 200.
4. Secret scan, initial commit, push to the new private repo.
5. User adds the six Actions secrets (docs/SECRETS.md) in GitHub UI.
6. Actions hardening: fork-PR approval, read-only workflow permissions.
7. Wave 1 dry run: build 1 game private (uses included minutes) to prove
   signing end-to-end before any public window.
