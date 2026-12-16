# iOS App Store plan — 200 Godot games, one private repo, Actions builds

Prep run 16 Dec 2026. **Nothing created, pushed, flipped, or submitted.**
User decisions already made: one single private repo; secrets in Actions
secrets; flip public only during build waves, then back to private
(chosen over paid private Mac minutes, code-cloneable warning given);
review notes carry a blank YouTube demo URL for his iPhone 12 recording;
real screenshots only.

## Proven in this prep run

- **Pilot export (Gemfall Atelier) on this Linux box: PASS.** Godot 4.7.2
  headless iOS export produced a complete Xcode project: bundle ID
  `com.msp.gemfallatelier`, DEVELOPMENT_TEAM RK6L4883X8, display name,
  iPhone+iPad family, min iOS 15.0, full icon set (RGB, no alpha),
  `PrivacyInfo.xcprivacy` with NSPrivacyTracking=false and required-reason
  API declarations (file timestamp DDA9.1/C617.1, system boot time 35F9.1,
  disk space E174.1/85F4.1 — engine-declared, no collected data).
  macOS-only remainder: xcodebuild archive, signing, IPA export, upload.
- **Orientation bug found + fixed:** Godot exports landscape-only
  orientations even for portrait games. `tools/fix_orientation.py` patches
  the exported Info.plist per game; verified on the pilot.
- **Screenshot pilot: PASS.** Real bot-played frames at exact
  1320×2868 (6.9") and 1284×2778 (6.5"), eyeballed — genuine gameplay,
  menu, pause. Tall-aspect empty space at the bottom is how the game
  really looks on tall phones; honest, optionally polish later.
  (6.9" set missed the pause frame — game ended first; capture script
  now wipes the save profile so shots start at level 1.)
- **Metadata pack: 200/200 generated, 0 validation problems.** Names all
  ≤30 chars, subtitles ≤30, keywords ≤100, categories mapped, prices
  random good-number prices $1.49–$4.99, catalogue $832.31 incl. 15 games >$10 and 8 games $20–$25 (user decision 16 Dec 2026; see IOS-PRICES.md), age 4+ (9+ tower-defense/archery).
- **Staged repo size: 474 MB** with audio, 337 MB without (dry run).

## Stages

1. **Repo creation (approval needed).** Name/owner confirm → sync tree →
   stamp iOS presets → secret scan → push private → user adds 6 Actions
   secrets → Actions hardening. See docs/REPO-PLAN.md, docs/SECRETS.md.
2. **Signing proof (1 game, private).** Build Gemfall Atelier on a macOS
   runner inside included minutes; install via TestFlight on iPhone 12.
   Proves cert/profile/altool chain before any public window.
3. **ASC records, wave 1 (10 games).** Web-UI record creation (API cannot)
   via browser automation in user's Chrome; then `asc_sync.py` pushes
   metadata/price/screenshots/review notes. User fills YouTube URLs +
   support/privacy URLs.
4. **Build wave 1** per docs/PUBLIC-FLIP-PROCEDURE.md (public window
   ≈10–20 min), upload IPAs to ASC, attach builds, submit on user's go.
5. **Repeat waves 2–20**, staggered; watch Guideline 4.3 responses and
   adjust pace/differentiation evidence before scaling.
6. **Release** per wave after approval; prices already set; territories
   excluding China mainland unless user opts into its declarations.

## User-only steps

- Approve repo creation + name; add the 6 secrets in GitHub UI himself
  (values never pass through chat/files).
- Create the Admin ASC API key (one-time download of the .p8).
- Decide: Small Business Program enrolment (15% vs 30% — recommend yes).
- Provide support + privacy policy URLs (TODO in all 200 metadata files).
- Record/upload iPhone 12 demo videos; paste YouTube URL per game into
  `asc/review-notes/<xyz>.md` (blank placeholder waiting).
- Final submit go, per wave. Paid Apps agreement/banking/tax already
  active (verified in workspace docs) — no action.

## Estimates

- Build: ≈6–9 macOS min/game; wave of 10 ≈10–20 min wall (parallel);
  full catalogue 1,200–1,800 min. Public window $0; private equivalent
  ≈$96–144/full rebuild beyond included minutes.
- ASC records: 200 UI creations, ~2–3 min each automated-with-checks →
  waves, not one sitting. Metadata/price/screenshots API-driven after.
- Screenshots: 200 games × 2–3 sizes on this server, sequential,
  ≈3–5 min/game at full res under software rendering → run in batches
  (or accept 6.9"-only set, which Apple scales down).

## Risks

Guideline 4.3 repetitive-content (main risk; waves + differentiation
evidence), name collisions at record creation, public-window code
exposure (accepted by user; procedure minimises), 1024 icon upscaled
from 512 (regenerate true 1024s before submission for sharpness),
iPad screenshot requirement for universal builds, review-time holiday
delays. Detail: docs/ASC-SETUP.md.
