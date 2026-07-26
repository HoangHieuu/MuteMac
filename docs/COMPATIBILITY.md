# Device Compatibility

Capability is detected per connected UID at runtime. “Advertised” means a Core
Audio property exists and reports settable; “verified” includes a real write,
stability read, and restoration on the development machine.

## Local hard-mute evidence — 2026-07-24

The latest probe enumerated three live inputs. “Advertised controls” reports
properties exposed by Core Audio; “selected policy” reports the mechanism
MicMute will actually use. Native device mute is preferred whenever the input
scope/main `kAudioDevicePropertyMute` property is writable. A writable stream
active bit is not sufficient by itself and does not change the selected policy.

| Device | UID | Transport | Channels | Advertised controls | Selected policy | Current result |
|---|---|---|---:|---|---|---|
| External Microphone | `BuiltInHeadphoneInputDevice` | Built-in | 1 | Native mute + master volume writable; one input stream active/writable | Native mute | Direct native round-trip writes/read-backs pass; packaged cross-process recording proof remains pending. |
| Hieu Microphone | `0B424…0003` | Continuity Capture | 1 | No native mute/master/channel volume; one input stream active/writable | Unsupported | Stream activity is not treated as a system-wide mute. Use the device's hardware control or a virtual microphone that supplies silence. |
| MacBook Pro Microphone | `BuiltInMicrophoneDevice` | Built-in | 1 | Native mute + master volume writable; one input stream active/writable | Native mute | Direct native round-trip writes/read-backs pass; packaged cross-process recording proof remains pending. |

Input-stream discovery remains useful for topology and legacy recovery, but
inactive stream read-back does not replace a cross-process recording test. The
packaged-app test must use an external recorder that is already consuming each
selected input, and must verify both stopped capture while native mute is set
and resumed capture after exact restoration.

The earlier 2026-07-23 scalar-zero results below are retained as historical
evidence, not as mute proof. The 2026-07-24 decibel inspection invalidated the
assumption that scalar `0` means silence.

## Local evidence — 2026-07-23

This section records the pre-stream implementation for root-cause history. It
is not the current muting policy and its volume timings must not be used as
hard-mute latency or silence evidence.

| Device | Transport | Channels | Advertised | Observed behavior | Result |
|---|---:|---:|---|---|---|
| External Microphone (`BuiltInHeadphoneInputDevice`) | Built-in | 1 | Native mute + master volume writable | Native flag has cleared unexpectedly and also remained set while a user recording stayed live; master volume remained zero and restored exactly | Historical attenuation round trip; no mute claim |
| MacBook Pro Microphone (`BuiltInMicrophoneDevice`) | Built-in | 1 | Native mute + master volume writable | Native mute cleared during live probing; master volume passed dwell and restored exactly | Historical attenuation round trip; no mute claim |
| Hieu Microphone (`0B424…0003`) | Other, transient | 1 | No mute/master/channel control | Non-mutating probe found no writable input control; device later disconnected | Explicitly unsupported while present; skipped while controllable inputs mute and blocks verified aggregate success |

The app never assumes devices sharing a category behave alike. A writable
native property still requires live read-back and stability verification. A
driver that fails that proof is reported as an operation failure rather than
silently falling back to volume attenuation.

## Required external matrix

| Category | Current evidence | Release gate |
|---|---|---|
| Bluetooth / AirPods | Not physically available in this workspace | Connect/disconnect, mute/restore, sleep/wake, repeated reconnect |
| Third-party Bluetooth headset | Not available | Same plus transport latency |
| USB microphone | Not available | Stream/native mute, unplug during mute, restoration |
| USB multichannel interface | Not available | Input-stream topology, concurrent playback, and layout change |
| BlackHole | Not installed | Expected unsupported/read-only behavior documented from actual probe |
| Loopback | Not installed | Virtual-device control and route changes |
| Aggregate device | Not configured | Topology changes and channel identity |
| Multiple displays / clamshell | Not established | Overlay display selection and focus behavior |

Record new results with `micmute-probe list`, `status --all-inputs`, individual
and aggregate guarded round trips, device and OS versions, mechanism, latency,
disconnect/reconnect outcome, and restoration values. Do not convert an
unavailable-device row to pass based on simulation.
