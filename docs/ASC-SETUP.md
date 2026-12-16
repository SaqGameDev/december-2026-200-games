# App Store Connect setup — what the API can and cannot do

## The hard limit

**App records cannot be created via the ASC API** (`POST /v1/apps` →
403 FORBIDDEN; Apple reserves record creation for the web UI / Transporter
era flows). So each of the 200 games needs a one-time record creation in
the ASC web UI: Apps → + → New App → platform iOS, name, primary language
English (U.S.), bundle ID `com.msp.<xyz>`, SKU `msp-<xyz>-ios`.
Bundle IDs themselves CAN be created via API (`tools/asc_profiles.py`
does it during builds), so the dropdown will already contain them.

Realistic path: browser automation in the user's own Chrome (his signed-in
session), in waves of 10 matching the build waves — never all 200 in one
sitting, and submission waves staggered for review risk (below).

## API-driven after record creation (Admin key)

- Metadata: name/subtitle, description, keywords, promotional text,
  support/marketing URLs, categories (`tools/asc_sync.py`)
- Age-rating declaration answers (expected 4+; 9+ for tower-defense and
  archery — mild cartoon violence; Apple computes the final rating)
- Price schedule: random good-number USD prices $1.49–$4.99 (Apple-valid ladder endings, IOS-PRICES.md);
  script resolves the point ID per app and sets base territory USA
- Screenshots: upload sets (6.9" required; 6.5" + iPad 13" also captured)
- Review notes incl. the developer-filled YouTube demo URL
- Builds: IPA upload via altool in CI; attach build to version via API
- Submit for review via API (reviewSubmissions) — only on explicit go

## Account state (verified from workspace docs, 1 Dec 2026)

- Team MR SAQLAIN PRODUCTIONS (SMC-PRIVATE) LIMITED, Team ID **RK6L4883X8**
- **Paid Apps Agreement ACTIVE** (to 26 Jul 2027), banking active,
  W-8BEN-E tax complete → paid apps can be sold; no blocker here
- Distribution cert L52VUK79M8 exists, expires 2027-11-23
- **Small Business Program NOT enrolled** → Apple takes 30% instead of
  15%. Enrolling is free and worth ~15 points on every sale; user action
  in ASC (Agreements → Small Business Program). Flagged as decision point.
- 417 existing apps on the account (340 Prepare for Submission etc.) —
  the 200 records join a crowded account; naming/SKU discipline matters.

## Risks specific to 200 similar paid games

- **Guideline 4.3 (spam / repetitive content):** 200 small paid games
  from one developer is exactly the pattern App Review flags. Mitigation
  already true and to be evidenced in review notes: 26 distinct gameplay
  systems, unique mechanics twist/theme/art/music/levels per game,
  staggered waves (10 at a time), no template-identical listings.
  Even so, expect some rejections; appeal with differentiation evidence.
- **Name collisions:** App Store names are first-come, unique per store.
  All 200 names are ≤30 chars and invented, but any could collide with an
  existing app; the UI will say so at record creation — rename then
  (bundle ID can stay).
- **Paid-upfront scrutiny:** no IAP/ads is a plus; review notes state it.
- **China mainland:** AIGC + security-assessment declarations now apply
  to China distribution (banner seen 16 Dec). Simplest: exclude China
  mainland from territories for these games unless user decides otherwise.
- **Age-rating questionnaire** gained location-sharing/dating questions
  (banner 16 Dec): answers are No for all 200 (offline, no accounts).
- **Privacy:** "Data Not Collected" for all; privacy policy URL still
  required in ASC — TODO_USER in every metadata file, never invented.
