# Privacy

MicMute operates entirely on local Core Audio properties.

## Data that is never collected

- microphone audio, samples, waveforms, or derived speech;
- unrelated keystrokes or typed text;
- meeting titles, browser URLs, application content, or active-app identity;
- analytics, advertising identifiers, accounts, or cloud-synced preferences.

There is no `URLSession`, Network framework connection, telemetry SDK, crash
reporter, audio recorder/engine, or Speech framework dependency in the source.
`scripts/privacy-audit.sh` enforces this review boundary.

## Local settings

`UserDefaults` stores shortcuts, device-control mode/pinned UID, onboarding and
feedback choices, plus the desired Launch at Login display value. Fallback
restoration values are atomically stored by device UID/channel signature in
`~/Library/Application Support/MicMute/volume-restoration.json`. The directory
is user-only (`0700`) and the file is user-readable/writable only (`0600`). A
failed durable save prevents the audio write. These values never leave the Mac.

## Diagnostics

Diagnostics are bounded to 500 runtime events. Fields are technical state,
mechanism, action, timing, error, and recovery reason. Device UIDs are SHA-256
hashed and truncated for correlation. OSLog does not emit raw UIDs. Export uses
an explicit Save panel and includes a privacy header. See
[Diagnostics](DIAGNOSTICS.md).

The app is designed to function when outbound network traffic is blocked.
