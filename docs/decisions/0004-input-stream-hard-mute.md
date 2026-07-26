# Decision: Disable Core Audio Input Streams for Hard Mute

Date: 2026-07-24

## Status

Superseded by [Decision 0005](0005-native-device-mute-parity.md)

## Context

A user recording remained audibly live while MicMute reported mute. Live HAL
inspection found two independent causes:

- `BuiltInMicrophoneDevice` maps input-volume scalar `0` to only `-12 dB`.
  Scalar read-back therefore proved minimum gain, not silence.
- The connected Continuity microphone exposes no device mute or gain controls,
  so the old All System Inputs implementation could only report a partial
  failure and leave that capture path live.

Both devices expose writable input AudioStream active-state properties. Apple
defines an inactive stream as disabled for I/O, while volume scalar is merely a
normalized hardware control whose minimum is device-dependent.

## Decision

This decision documents the retired stream-first implementation. It remains
valuable as recovery/history, but it is no longer the production hard-mute
policy because an already-open cross-process client can continue capturing
after a stream-active write. See Decision 0005 for the native device-mute
parity policy.

AudioStream IDs are never persisted. Restore re-enumerates the device and
requires the same ordered starting-channel, channel-count, and terminal-type
signature before restoring the exact original active bits.

A trustworthy native mute may remain a fallback when complete stream
deactivation is unavailable. Exact UIDs with known semantically ineffective
native mute never fall back to that flag. Volume scalar zero no longer creates
or earns a verified mute state; old volume snapshots are restore-only recovery
data.

All-input discovery fails closed after a device is identified as an input. An
unreadable descriptor or incomplete stream set cannot disappear from aggregate
verification.

## Alternatives Considered

1. Keep scalar-zero fallback. Rejected because the local minimum is `-12 dB`
   and captured speech remains live.
2. Trust native mute after longer read-back. Rejected for the two proven UIDs
   because the flag can remain set while capture is live.
3. Use process input-mute properties. Rejected because Apple scopes those to
   MicMute's own process, not meeting or recording applications.
4. Claim Core Audio hog mode. Rejected because exclusive-device ownership can
   disrupt output on duplex interfaces and has weaker restoration semantics.

## Consequences

Positive:

- The built-in and Continuity microphone on the development Mac both have a
  public control that removes their input streams from I/O.
- Minimum gain can no longer produce a false red `MUTED` result.
- Stream restoration is UID-bound, topology-checked, crash-recoverable, and
  exact for streams that were already inactive.
- A completed stream snapshot is re-applied after an observed or restart-time
  external stream activation; an explicit Unmute remains the only operation
  that clears the intent.

Tradeoffs:

- Recording clients may see an unavailable/NULL input and may need to
  reinitialize when streams return.
- Aggregate and duplex hardware can couple stream topology or clocks, so
  physical USB/aggregate playback and restoration tests remain required.
- A device with neither complete stream deactivation nor trustworthy native
  mute remains explicitly unsupported.

## Follow-Up

- Run a packaged-app recording test with capture already active in another
  process, then verify unmute resumes capture.
- Test duplex USB playback, aggregate/subdevice ordering, sleep/wake,
  coreaudiod restart, and device topology changes while muted.
- Keep the shipped application free of audio-capture APIs; acoustic validation
  remains an explicit external test.
