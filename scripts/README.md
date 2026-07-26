# Scripts

- `build-app.sh` — release/debug Swift build, conventional `.app` assembly,
  privacy manifest/icon copy, signing, signature and plist validation.
- `run-app.sh` — builds and opens the app with a stable local Apple Development
  identity when one is available, preserving privacy grants across rebuilds.
- `check.sh` — Swift format lint, automated tests, app build, privacy-manifest
  lint, non-mutating device probe, and privacy audit.
- `package-release.sh` — assembles a versioned Apple Silicon ZIP, verifies the
  archive, and writes its SHA-256 file; without a signing identity it is local
  evidence only.
- `stability-run.sh` — monitors an already-running app for the configured
  interval and records bounded CPU/RSS/process-liveness evidence as CSV.
- `privacy-audit.sh` — checks source APIs, privacy-manifest declarations, linked
  frameworks, telemetry/analytics SDKs, and unnecessary usage descriptions.
- `bin/harness` / `bin/harness.exe` — ignored optional Harness compatibility
  binaries; they are not part of the MicMute workflow.

`build-app.sh` accepts `CONFIGURATION=debug|release` and
`CODE_SIGN_IDENTITY`. Without an identity it uses an ad-hoc development
signature, which is not a distributable release signature. With a Developer ID
identity it enables hardened runtime and secure timestamping for notarization.
Apple Development identities enable hardened runtime without a distribution
timestamp. `run-app.sh` discovers one automatically and falls back to ad-hoc
signing when the keychain has none.

The stability monitor defaults to 24 hours and 60-second samples. Override it
for a shorter rehearsal with `MICMUTE_STABILITY_DURATION_SECONDS` and
`MICMUTE_STABILITY_INTERVAL_SECONDS`.
