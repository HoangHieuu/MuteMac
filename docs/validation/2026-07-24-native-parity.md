# Native-Mute Parity Validation — 2026-07-24

## Purpose

This note records the same-device acoustic check for the native mute selector
used by MicMute and the Mic Drop reference app. It supplements, rather than
replaces, the broader hardware matrix in `docs/VALIDATION.md`.

## Setup

- Apple Silicon Mac, macOS 26.5.2.
- External FFmpeg/AVFoundation recorder opened before the mute transition.
- Synthetic speech stimulus from `say`, routed to the MacBook speakers.
- Recorder was bound explicitly to each built-in input:
  - `MacBook Pro Microphone` (`BuiltInMicrophoneDevice`)
  - `External Microphone` (`BuiltInHeadphoneInputDevice`)
- A read-only Core Audio process-object query independently reported the active
  FFmpeg PID on `MacBook Pro Microphone[BuiltInMicrophoneDevice]`; the test did
  not infer routing from the system default.
- The packaged `build/MicMute.app` was also exercised through its registered
  global Command-E shortcut while the external recorder remained open.
- MicMute itself did not record audio; the recorder was an independent process.

## Observed A/B

| Input | Active capture (mean / peak) | Native-muted capture (mean / peak) | Restore |
|---|---:|---:|---|
| MacBook Pro Microphone | `-52.7 / -33.2 dB` | `-91.0 / -91.0 dB` (FFmpeg floor) | Speech resumed |
| External Microphone | `-32.1 / -21.6 dB` | `-91.0 / -91.0 dB` (FFmpeg floor) | Speech resumed |

The mute write and read-back used the input-scope, main-element
`kAudioDevicePropertyMute` address. `micmute-probe roundtrip --uid
BuiltInMicrophoneDevice --confirm-audio-change` separately verified the
controller's native write, 150 ms status dwell, and exact restore.

## Packaged-app active → muted → active proof

With FFmpeg explicitly opened on AVFoundation audio index `2` (`MacBook Pro
Microphone`), the production bundle's global shortcut produced:

- audible synthetic-speech samples before mute (peaks up to `-22.9 dB`);
- consecutive all-zero PCM windows throughout the muted phase; and
- resumed synthetic-speech samples after unmute (peaks up to `-23.3 dB`).

Both built-in native mute properties read `0` after the restore shortcut. A
separate packaged-app run held the native mute for the whole capture and
measured `-91.0 dB` mean/peak, FFmpeg's displayed silence floor.

## Limits

This is a local development-machine check with synthetic audio. It does not
cover Continuity, Bluetooth, USB, aggregate, or virtual devices, and it does
not prove that an arbitrary driver honors native mute. Continuity Capture on
this Mac exposes no writable device-level mute and remains explicitly
unsupported. The packaged built-in-input gate passed; the other hardware
classes remain release-matrix gates.
