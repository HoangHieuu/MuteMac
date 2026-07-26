# MicMute

MicMute is a native macOS menu-bar utility for verified, system-level
microphone mute. By default it controls every compatible Core Audio input so an
app cannot bypass mute by selecting a non-default microphone. Follow-default
and pinned-device modes remain available. MicMute supports toggle and
hold-to-mute shortcuts and never captures audio or synchronizes meeting-app
buttons.

> When MicMute reports that a microphone is muted, it has changed and read back
> the device-level Core Audio mute flag that applies below individual clients,
> matching the mechanism used by Mic Drop. A device is never reported muted when
> it exposes no writable control that MicMute can verify. Minimum input gain and
> stream activity alone are never presented as silence.

## Current status

The source app, local bundle pipeline, Core Audio probe, and automated suite are
implemented. The mute transaction now uses `kAudioDevicePropertyMute` on the
input device, the same public Core Audio control used by Mic Drop, and verifies
immediate plus stable read-back. That device-level property is visible to
already-open Chrome, Messenger, Meet, and other HAL clients in a way that
stream-active toggles are not. On this development Mac the two built-in inputs
advertise writable native mute and the Continuity input is explicitly reported
unsupported because it has no device-level mute control. A final packaged-app
recording test remains a release gate, and macOS Dictation/Siri can override
native mute flags.

The repository does **not** yet contain a publicly distributable release. A
Developer ID signature, Apple notarization credentials, the unavailable-device
hardware matrix, long-duration soak evidence, and an owner-selected open-source
license remain release gates. See [Acceptance status](docs/ACCEPTANCE.md).

## Requirements

- Apple Silicon Mac
- macOS 15 Sequoia or later
- Xcode 16 or later with the macOS SDK and Swift 6 toolchain

The app uses only Apple frameworks: SwiftUI, AppKit, Core Audio, Core Graphics,
ServiceManagement, OSLog, and CryptoKit.

## Build and run

```sh
swift test --parallel
./scripts/run-app.sh
```

The run script produces and opens `build/MicMute.app`. It uses the first local
Apple Development identity when available so macOS can preserve Input
Monitoring across rebuilds; otherwise it falls back to an ad-hoc signature and
explains that permission must be granted again after each rebuild. Quit an
already-running copy from its menu before rerunning the script.

`scripts/build-app.sh` remains the non-launching bundle command. It uses an
ad-hoc signature unless `CODE_SIGN_IDENTITY` is set, validates the signature,
and checks `Info.plist`.

Run all repository checks:

```sh
./scripts/check.sh
```

## Safe Core Audio probe

Non-mutating discovery and status:

```sh
swift run micmute-probe list
swift run micmute-probe status --all-inputs
swift run micmute-probe status --uid DEVICE_UID
```

Explicit reversible hardware test:

```sh
swift run micmute-probe roundtrip --all-inputs --confirm-audio-change
swift run micmute-probe native-roundtrip --all-inputs --confirm-audio-change
```

Safe recovery after an interrupted restoration (quit MicMute first):

```sh
swift run micmute-probe recover --confirm-audio-change
```

The controller round trip runs only when the selected scope is initially
verified active. It applies the selected native mute, verifies again after a
150 ms dwell, restores the saved state, and verifies restoration. The
`native-roundtrip` command probes the device-level property directly and is
useful for comparing a device with Mic Drop. A partial system-wide attempt is
always restored before the probe reports the unsupported input. Both commands
refuse to unmute an initially muted or unknown input.

The controller also keeps a UID/topology-bound transaction record while a
legacy stream mute is being recovered. Records written by the previous
stream-first build are migrated on explicit Unmute: native mute is cleared
first, then the exact saved stream topology is restored. This prevents an old
snapshot from making the new app claim a verified mute on an unsupported
device.

## How it works

MicMute chooses controls in this order:

1. Writable native device mute (`kAudioDevicePropertyMute`) on the input scope,
   with immediate read-back and a stability dwell.
2. A stream transaction only when a hardware provider explicitly declares
   cross-process stream semantics verified; the normal Core Audio provider does
   not make that claim.
3. An explicit unsupported state—never a fake muted icon or a volume-zero
   “mute.”

Volume snapshots created by older builds remain restore-only recovery data.
Scalar zero is a device's minimum gain and cannot earn a verified mute state.

All System Inputs is the initial mode. Each device is verified independently;
one unsupported or failed input prevents a successful aggregate mute state.
Follow System Default and pinned modes remain available, and pinned mode stores
the device’s persistent Core Audio UID without silently switching devices.

## Permissions

Manual menu control and the registered toggle shortcut need no protected
permission. Hold-to-mute uses macOS Input Monitoring because it must observe
both key-down and key-up. Custom shortcuts accept Command, Option, Control, or
Shift with the reliable key families in the SPEC; common conflicts are warnings
rather than hard blocks. MicMute does not ask for Accessibility or
microphone-recording permission. See
[Permissions](docs/PERMISSIONS.md).

## Privacy

- No audio capture or analysis
- No network client, telemetry, analytics, accounts, or cloud sync
- No storage or logging of unrelated keyboard input
- Bounded local diagnostics with hashed device UIDs; export is manual

See [Privacy](docs/PRIVACY.md) and run `./scripts/privacy-audit.sh`.

## Documentation

- [Product behavior](docs/product/README.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Acceptance status](docs/ACCEPTANCE.md)
- [Device compatibility](docs/COMPATIBILITY.md)
- [Validation guide](docs/VALIDATION.md)
- [Release guide](docs/RELEASE.md)
- [Contributing](CONTRIBUTING.md)
- [Security reporting](SECURITY.md)

The full product authority remains [SPEC.md](SPEC.md).
