# Architecture

## Guarantees

`SPEC.md` is product authority. The architecture protects four invariants:

1. Core Audio state—not a cached Boolean—is authoritative.
2. Success feedback follows write/read-back verification.
3. Stream restoration is bound to a persistent device UID and exact topology;
   legacy volume restoration remains UID/channel-bound.
4. Native device-mute transactions require immediate and stable read-back.
   Stream transactions persist `muting`, `muted`, or `restoring` before each
   phase boundary only for an explicitly provider-verified compatibility path
   or for legacy recovery, so a partial restore cannot discard exact originals.
5. Audio work is serialized; stale device operations cannot update a new target.
6. Aggregate success requires every connected input to be verified muted;
   unsupported or failed inputs remain an explicit partial failure.

## Components

```mermaid
flowchart LR
  UI["Menu bar / Settings / Onboarding"] --> Model["AppModel"]
  ToggleKeys["RegisteredToggleShortcutMonitor"] --> Model
  HoldKeys["GlobalShortcutMonitor"] --> Model
  Life["Sleep / wake / screen lock"] --> Model
  Model --> Controller["MicrophoneController actor"]
  Controller --> HAL["CoreAudioHardware"]
  HAL --> Devices["macOS input devices"]
  HAL -- "property listeners" --> Model
  Controller --> Restore["UID-keyed restoration store"]
  Model --> Overlay["Nonactivating overlay"]
  Model --> Logs["Bounded local diagnostics"]
```

### `CoreAudioHardware`

Enumerates only devices with input channels, reads persistent UIDs, identifies
the default input, inspects property presence/settable status without mutation,
enumerates input AudioStreams, reads/writes their global active state, retains
device-level native mute and legacy scalar restoration access, and installs
Core Audio property listeners. It never opens or captures an audio stream. Once
a device is proven to have input channels, descriptor failures propagate so
aggregate verification cannot silently omit it.

### `MicrophoneController`

An actor plus an asynchronous transaction gate serializes resolution, snapshot
persistence, mutation, verification, device transitions, and restoration. In
the default All System Inputs mode it enumerates all live inputs, applies each
device's selected mechanism, and derives one aggregate status. Native device
mute is selected whenever the input-scope `kAudioDevicePropertyMute` property is
writable; the write is followed by immediate and stable read-back. A single
unsupported or failed input prevents a verified aggregate mute result. Stream
snapshots remain UID/topology-scoped for an explicitly verified provider
compatibility path and for legacy recovery, but ordinary Core Audio
stream-active state is not presented as a cross-process privacy boundary.
Scalar-zero snapshots made by older versions are restore-only and cannot create
a verified mute result. A legacy stream snapshot on a native-capable device is
migrated on explicit Unmute by clearing native mute first and then restoring the
exact topology. Restoration writes first persist an in-progress marker; mixed
values after a failure or restart remain an explicit retryable error until
every original value is verified.

### Shortcut monitors

`RegisteredToggleShortcutMonitor` registers exactly one native macOS hot key,
suppresses repeat until its registered release event, and needs no Input
Monitoring permission. A separate listen-only Core Graphics session event tap
receives key-down and key-up for hold-to-mute. Its router ignores toggle events,
compares only the configured hold combination, and never stores unrelated key
content. A watchdog checks the active hold trigger to recover a lost key-up.
Disabled taps are re-enabled; sleep/wake recreates both monitors.

### `AppModel`

The main-actor coordinator owns observable UI state. It responds to audio
listeners, device topology, shortcuts, app activation, sleep/wake, screen lock,
and termination. During hold-to-mute, external unmute is re-enforced without a
restore gap when device topology changes. While aggregate toggle mute is active,
a newly connected writable input is muted. Debounced observer refreshes carry a
user-action generation so stale work cannot re-mute after an Unmute, and
listener registration retries after transient Core Audio enumeration failure.
Outside a retained native-mute transaction (or an explicit legacy recovery),
ordinary external gain/native changes replace the displayed state.

### UI and feedback

SwiftUI supplies the menu bar, settings, and onboarding. AppKit supplies the
shortcut recorder and a borderless nonactivating overlay positioned on the
pointer display. The overlay is centered and clamped to the intersection of
physical, visible, and hardware-safe screen bounds. State always has text and
an accessibility label in addition to color. Reduce Motion removes overlay fading.

### Persistence and diagnostics

`AppPreferences` is one versioned JSON value in `UserDefaults`. Restoration
snapshots use atomic, user-only Application Support JSON keyed by device UID;
snapshot persistence errors prevent mute writes. Diagnostics retain at most 500
allowlisted technical events in memory, hash device UIDs with SHA-256, use OSLog
public fields only for event/category, and write a file only after a manual
Save-panel action.

## Runtime state flow

```mermaid
stateDiagram-v2
  [*] --> unknown
  unknown --> unmuted: read verified active
  unknown --> mutedNative: native mute read true
  unknown --> mutedByStreamDeactivation: explicit-provider stream proof
  unmuted --> mutedNative: native write stable + verified
  unmuted --> mutedByStreamDeactivation: provider-compatible writes verified
  mutedNative --> unmuted: native clear + verified
  mutedByStreamDeactivation --> unmuted: UID/topology matched restore + verified
  mutedByVolumeFallback --> operationFailed: legacy minimum gain is not silence
  unmuted --> unsupportedDevice: no writable strategy
  mutedNative --> operationFailed: write/read mismatch
  mutedByStreamDeactivation --> operationFailed: unsafe or failed restoration
  unknown --> deviceDisconnected: pinned UID absent
  unknown --> noInputDevice: no default input
```

Missing Input Monitoring is explained as a hold-to-mute limitation without
replacing the verified audio state. Registered toggle and manual mute remain
available.

## Build and distribution

Swift Package Manager builds the library, GUI executable, probe, and tests.
`scripts/build-app.sh` assembles the conventional `.app` bundle, copies the
privacy manifest and icon, signs, and verifies it. Direct release signing and
notarization are intentionally separate because they require repository-owner
credentials.
