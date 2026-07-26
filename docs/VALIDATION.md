# Validation Guide

## Automated checks

```sh
./scripts/check.sh
```

The check runs Swift format lint, XCTest, a release app build, strict signature
and property-list validation, a non-mutating live Core Audio probe, and the
privacy audit. The XCTest suite covers native device-mute read-back,
transactional legacy-stream restoration, delayed-state rejection, rollback,
UID/topology-bound exact restoration, restart and partial-restoration recovery,
legacy gain-snapshot recovery without a mute claim, active and muted device
transitions, pinned disconnect/reconnect, explicit unsupported state, hold
restoration and repeat suppression, lost key-up, aggregate all-input behavior,
shortcut validation, defaults/persistence, bounded diagnostics, fail-closed
Core Audio enumeration, and 10,000 simulated hold transitions.

The 2026-07-24 run passed all 87 tests, the release bundle checks, live input
enumeration, and the privacy audit. The repository Swift-format lint now also
passes without warnings.

## Local hardware proof

```sh
swift run micmute-probe list
swift run micmute-probe status --all-inputs
swift run micmute-probe roundtrip --all-inputs --confirm-audio-change
swift run micmute-probe native-roundtrip --all-inputs --confirm-audio-change
swift run micmute-probe roundtrip --uid DEVICE_UID --confirm-audio-change
```

After an interrupted operation, quit the app and restore only UID/topology-bound
inputs that still match the saved hard-mute state (or a legacy saved gain):

```sh
swift run micmute-probe recover --confirm-audio-change
```

The guarded round trip never un-mutes an initially muted/unknown device. If an
aggregate attempt is partial, it restores every applied change before exiting
with the unsupported/failure detail. `native-roundtrip` probes the exact
device-level selector used by Mic Drop. Capture all output in the compatibility
result. A full aggregate pass requires:

1. initial verified active state;
2. every controllable input's native mute verified;
3. the same verified state after the 150 ms dwell;
4. verified restoration of every original native flag (and any legacy stream
   state being migrated);
5. recorded operation latency. Compare a single-device mute P95 with the
   `SPEC.md` target of less than 100 ms; report aggregate latency separately
   because an All System Inputs action may contain several serialized device
   transactions. The old 42.14 ms measurement came from the retired
   volume-attenuation path and is not hard-mute evidence.

A partial result is expected—not a pass—while any connected input lacks a
writable device-level mute control. Verify that every controllable native flag
became set, restoration was exact, and the aggregate UI never claimed `MUTED`
on a partial result.

## Native UI proof

Build and open `build/MicMute.app`, then verify through the macOS accessibility
tree and visible UI:

- onboarding presents all five complete steps at 700×540;
- the live state/device/mechanism is exposed as one accessible element;
- every action has a text label and keyboard access;
- shortcut recorders expose button role, label, value, and help;
- settings tabs expose General, Shortcuts, Audio, and Privacy;
- permission-denied state explains recovery while manual mute works;
- successful mute updates only after native read-back and stability
  verification, and the selected mechanism is disclosed;
- the overlay does not become key and disappears automatically;
- unmute restores native flags and any legacy stream-active bits before ending
  the test.

Do not grant Input Monitoring, enable Launch at Login, or alter other persistent
system settings during unattended validation. Those flows require an explicit
manual test session and restoration afterward.

## Hardware and lifecycle matrix

For every device in `docs/COMPATIBILITY.md`:

1. Record initial state and values.
2. Test menu toggle, global toggle, and hold while another app is active.
3. Test auto-repeat and lost key-up.
4. Disconnect during mute and during restore.
5. Reconnect and verify UID/capability refresh.
6. Switch default device while active and while logically muted.
7. Sleep/wake and screen lock during a hold.
8. Confirm no stale value reaches a different UID or stream topology.

Run the packaged app while another process is already consuming the selected
microphone. Verify that speech/synthetic test audio stops after the native-mute
confirmation and resumes after exact restoration without restarting the client.
The test recorder must remain external to MicMute so the shipped binary never
requests microphone-recording permission or captures audio.

The isolated native-parity run on 2026-07-24 used an already-open FFmpeg
AVFoundation recorder plus a synthetic `say` stimulus. With the recorder bound
to each built-in input, the unmuted captures measured approximately
`-52.7/-33.2 dB` (mean/peak) for the MacBook microphone and
`-32.1/-21.6 dB` for the external input; after the same input-scope/main
`kAudioDevicePropertyMute` write, both measured the FFmpeg silence floor
`-91.0/-91.0 dB`, then resumed after restoration. The direct controller
round-trip also reported native mute and restore verification for the MacBook
input. This binds the acoustic check to the same device UIDs rather than
assuming the system default, but it is still a local development-machine
result, not a complete hardware matrix.

For multiple displays, move the pointer to each display before acting and confirm
the nonactivating overlay appears there without focus change.

## Stability and resource proof

The release gate requires a real 24-hour run plus the automated 10,000-transition
suite. Sample the app at idle and under repeated action:

```sh
open build/MicMute.app
./scripts/stability-run.sh
```

The monitor defaults to 24 hours with 60-second samples, fails if the process
exits, and records UTC time, PID, physical footprint, RSS, CPU, and elapsed
process time under `build/validation/`. The SPEC memory threshold is evaluated
against macOS physical footprint; RSS is retained as a secondary diagnostic.
The monitor never changes microphone state.

Pass conditions from `SPEC.md`: idle CPU below 0.5%, physical footprint below
75 MB, no unbounded growth, no crash, no listener/resource leak through repeated
reconnect, and no degradation in mute latency.

## Release proof

Follow `docs/RELEASE.md`. A public artifact is not complete until Developer ID
verification, notarization acceptance, stapling, Gatekeeper assessment, checksum,
offline launch/action, and a clean-Mac install all pass.
