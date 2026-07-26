# Release Guide

Local ad-hoc bundles are development evidence, not public releases.

## Prerequisites

- Repository-owner approval of version and release notes
- Selected open-source license
- Apple Developer Program team and Developer ID Application identity
- A `notarytool` keychain profile or App Store Connect API credentials
- Completed hardware, accessibility, permission, login, offline, and 24-hour
  validation in `docs/ACCEPTANCE.md`

## Build and sign

```sh
export CODE_SIGN_IDENTITY='Developer ID Application: ORGANIZATION (TEAMID)'
./scripts/build-app.sh
codesign -dvvv --deep build/MicMute.app
codesign --verify --deep --strict --verbose=2 build/MicMute.app
```

The repository does not store identities, certificates, passwords, API keys, or
notary profiles. When `CODE_SIGN_IDENTITY` is present, the build script enables
the hardened runtime and a secure timestamp. Its default ad-hoc path omits both
and cannot be mistaken for distributable signing.

## Archive, notarize, and staple

```sh
./scripts/package-release.sh
xcrun notarytool submit build/release/MicMute-0.1.0-macos-arm64.zip \
  --keychain-profile NOTARY_PROFILE \
  --wait
xcrun stapler staple build/MicMute.app
xcrun stapler validate build/MicMute.app
spctl --assess --type execute --verbose=4 build/MicMute.app
```

The packaging script refuses malformed versions, rebuilds and verifies the app,
tests the ZIP, and creates the adjacent SHA-256 file. Without
`CODE_SIGN_IDENTITY`, its output remains local ad-hoc evidence only.

Apple documents `notarytool` as the supported command-line submission path and
requires a Developer ID-signed upload for direct distribution:
[Notarizing macOS software](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

## Final release checks

- Install from the archive on a clean Apple Silicon Mac without bypassing
  Gatekeeper.
- Confirm the stapled ticket while offline.
- Confirm no microphone/Accessibility prompt appears.
- Exercise permission denied, grant, revoke, and recovery.
- Enable Launch at Login, log out/in, verify startup preservation, disable it,
  and verify unregistration.
- Block outbound traffic and run startup, menu, both shortcut modes, settings,
  and diagnostics.
- Publish archive, checksum, source tag, compatibility matrix, known limitations,
  privacy/permission docs, and release notes together.

## Mac App Store evaluation

Evaluate separately after direct distribution is stable. The current direct
build intentionally avoids App Sandbox because global listen-only shortcut
monitoring and broad Core Audio device-property control need an explicit sandbox
feasibility review. Do not weaken device control or misrepresent permissions to
force store eligibility.
