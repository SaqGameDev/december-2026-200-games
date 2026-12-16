# Public-window build procedure (user decision, 16 Dec 2026)

Decision: the repo stays **private**, flips **public only while a build
wave runs** (public repos get free unlimited standard-runner minutes,
including macOS), then flips **back to private**. Chosen over paying for
private macOS minutes after being warned the code is cloneable during
the window. This document minimises that window and its blast radius.

## Facts that shape the procedure

- While public, anyone can clone/fork the full source. Flipping back
  does **not** undo copies, forks, or caches. Treat every public window
  as permanent publication of whatever is in the repo at that moment.
- Secrets are **not** exposed by going public: Actions secrets stay
  encrypted, are never shown in logs (masked), and are never passed to
  workflows triggered from forks. The risk is code exposure, not keys —
  provided no secret was ever committed (`.gitignore` + pre-push scan).
- Workflow run logs and artifacts of a public repo are publicly visible/
  downloadable while it is public. IPAs contain the compiled game + pck;
  anyone downloading one gets the game files (not signing keys).
- GitHub terms: public-repo Actions minutes are free for public repos;
  using them requires the repo to genuinely be public during the runs.
  This procedure does exactly that and nothing to evade billing systems.

## Hardening already in the workflow

- `workflow_dispatch` only — no push/PR triggers, so no fork or PR can
  start a run. (Also set repo Settings → Actions → "Require approval
  for all outside collaborators" / fork PR approval, belt-and-braces.)
- `permissions: contents: read` — the workflow token cannot write.
- Secrets referenced only in the steps that need them; never echoed.
- Artifact retention 14 days; delete artifacts after download.
- One wave per window (10 games, max-parallel 10): a wave should finish
  in roughly 10–20 minutes of wall time, so the public window is short.

## Checklist — every wave

Before flipping:
- [ ] Wave's games final (no code changes expected mid-window)
- [ ] Secret scan clean: `git grep -iE "p8|p12|password|BEGIN.*PRIVATE"` —
      only names/placeholders, no values; no `*.keystore`, `*.mobileprovision`
- [ ] Actions settings: fork-PR approval required; workflow permissions read-only
- [ ] Previous wave's artifacts downloaded and deleted

Flip + build:
- [ ] Settings → General → Danger Zone → Change visibility → Public
- [ ] Immediately run Actions → build-ios → games=`waveN`, upload=`testflight`
- [ ] Watch the run; do not push commits during the window
- [ ] All matrix jobs green; IPAs uploaded to ASC (or artifacts downloaded)

Flip back:
- [ ] Settings → Change visibility → Private, as soon as the run ends
- [ ] Verify private (repo page shows lock; logged-out URL 404s)
- [ ] Delete run artifacts if upload was artifact-only
- [ ] Note date/window length in the wave log

## Cost comparison (estimates, standard runners)

Per game: checkout + Godot cache restore ≈1–2 min, Godot export ≈1 min,
archive + IPA export ≈3–6 min → **≈6–9 macOS minutes per game**.
200 games ≈ **1,200–1,800 macOS minutes** for a full-catalogue build.

- Private: macOS minutes bill at 10× the Linux rate against included
  minutes (Free plan: 2,000 min/mo → 200 macOS min ≈ 25 games), then
  ≈$0.08/min → full catalogue ≈ **$96–144 per complete rebuild**.
  A 10-game wave ≈ $5–7 beyond included minutes.
- Public window: $0, at the cost of code exposure described above.
- Alternatives kept on record: private + paid minutes; batching waves
  monthly inside included minutes (~25 games/mo free); self-hosted Mac
  (none available); larger paid plan. User chose the public window.
