# Decision: Use Native Device Mute for Cross-Process Capture

Date: 2026-07-24

## Status

Accepted

## Context

MicMute's first hard-mute implementation disabled
`kAudioStreamPropertyIsActive`. A live Chrome audio service continued to own
the microphone while those stream bits were inactive, so Messenger/Google Meet
could still receive speech. Minimum input volume is also not a mute: on this
Mac scalar zero maps to only `-12 dB`.

The installed Mic Drop reference app is sandboxed, has no driver or helper, and
its executable writes the public Core Audio device mute selector
`kAudioDevicePropertyMute` at input scope/main element. That is the device-level
control intended to sit below ordinary Core Audio clients.

## Decision

For every input device that advertises a writable
`kAudioDevicePropertyMute`, MicMute uses that native device mute as the primary
mechanism. A mute is reported only after an immediate read-back and a stable
read after a short dwell. The operation is applied independently to every
connected input in All System Inputs mode; an unsupported input prevents a
verified aggregate result.

`kAudioStreamPropertyIsActive` remains available only for an explicitly
provider-verified compatibility path and for restoring stream transactions
written by older MicMute builds. The normal `CoreAudioHardware` provider does
not mark stream deactivation as cross-process-safe. A stream-only device is
therefore `Unsupported`, not `Muted`.

Legacy stream snapshots on a native-capable device are migrated during explicit
Unmute: native mute is cleared first, then the saved UID/topology-bound stream
state is restored. A legacy stream snapshot on a device without native mute is
shown as pending recovery and never earns a verified mute claim.

## Alternatives considered

1. Keep stream deactivation as the default. Rejected because an already-open
   Chrome/WebRTC client can continue its capture path after the stream property
   changes.
2. Set input volume to zero. Rejected because it is attenuation and hardware
   dependent, not silence.
3. Use process-mute selectors. Rejected because those selectors are scoped to
   the calling process and cannot mute Chrome or Messenger.
4. Install a virtual/null microphone. This would provide a stronger zero-sample
   boundary for unsupported hardware, but requires a separate Audio Server
   Driver Plug-in and per-application device selection. It is outside the
   current no-driver Mic Drop parity scope.

## Consequences

- Existing Chrome, Messenger, Meet, AVFoundation, and AUHAL clients observe the
  same device-level mute flag without needing an app-specific integration.
- Devices whose drivers do not expose or honor native mute are named as
  unsupported instead of producing a false privacy signal. Users can use the
  device's hardware switch or a virtual microphone for those inputs.
- Native mute may still be overridden by macOS Dictation/Siri or a defective
  driver; the UI and compatibility docs disclose that limitation.
- The previous stream transaction machinery and recovery metadata remain
  useful for migration and explicitly verified providers, but they are not the
  default privacy boundary.

## Validation

- Native read/write/read-back/idempotency and failure tests pass.
- A strict policy test proves that a writable stream without a provider
  cross-process proof is rejected.
- A migration test proves that a legacy stream snapshot on a native device is
  cleared safely on explicit Unmute.
- The live `micmute-probe native-roundtrip` writes the exact selector and
  restores each device's original native flag. A packaged recorder/Chrome
  acoustic test remains a release gate.

