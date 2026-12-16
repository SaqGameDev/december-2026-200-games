# GitHub Actions secrets — names only, values never in the repo

Add these in the repo: Settings → Secrets and variables → Actions.
Only the account owner should paste values, directly into GitHub's UI.
Never commit them, never put them in chat, never print them in logs
(the workflow never echoes them; GitHub also masks known secret values).

| Secret name | What it is | How the user creates it |
|---|---|---|
| `ASC_KEY_ID` | App Store Connect API key ID (10 chars) | ASC → Users and Access → Integrations → App Store Connect API → generate key, **Admin** role |
| `ASC_ISSUER_ID` | Issuer ID (UUID) shown above the keys list | Same ASC page |
| `ASC_KEY_P8_BASE64` | The `AuthKey_<id>.p8` file, base64-encoded | Download once at creation (Apple never shows it again), then `base64 -i AuthKey_XXXX.p8` and paste the output |
| `DIST_CERT_P12_BASE64` | Apple Distribution certificate + private key (.p12), base64 | Already exists: shared cert L52VUK79M8 (expires 2027-11-23), .p12 kept in the signing folder. Base64-encode that file |
| `DIST_CERT_PASSWORD` | Password protecting that .p12 | The password set when the .p12 was exported |
| `KEYCHAIN_PASSWORD` | Throwaway password for the CI runner's temporary keychain | Invent any long random string; only used inside the runner |

Notes:
- Admin role is needed because the pipeline creates bundle IDs and
  provisioning profiles via the API. A Developer/App Manager key cannot.
- Provisioning: no fastlane match. `tools/asc_profiles.py` creates/reuses
  an App Store profile per bundle ID through the ASC API at build time,
  signed against the existing distribution cert. Nothing profile-shaped
  is stored in the repo.
- Fork PRs never receive secrets, and the workflow has no PR trigger at
  all — see docs/PUBLIC-FLIP-PROCEDURE.md.
- If a secret is ever exposed, revoke in this order: ASC API key (ASC →
  Integrations), then distribution cert (developer.apple.com → Certificates;
  revoking breaks already-installed TestFlight builds, so last resort).
