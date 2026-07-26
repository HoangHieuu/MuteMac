# Decision: Stability-Verify Native Mute Before Reporting Success

Date: 2026-07-23

## Status

Superseded by `0004-input-stream-hard-mute.md`

## Context

The local default input (`BuiltInHeadphoneInputDevice`) reports a present,
writable native Core Audio mute property. A write followed by immediate read
returns muted, but the property returns to active within 150 ms without an app
unmute. Reporting that state as durable mute would violate the specification’s
no-false-safety guarantee and make built-in control ineffective.

The same device exposes a writable master input-volume scalar that remains zero
and restores exactly.

A later user recording exposed a stronger failure: the same native property
could remain set and read back as muted while captured audio stayed live. A
property stability delay cannot detect that semantic mismatch.

## Decision

Native mute remains the first strategy, but successful immediate read-back is
followed by a short 35 ms stability read. If native mute does not remain set,
the device receives a runtime override to master or per-channel fallback when
available. The fallback is then written and verified before success feedback.

The exact built-in UIDs `BuiltInHeadphoneInputDevice` and
`BuiltInMicrophoneDevice` receive a deterministic compatibility override to
master-volume fallback when that property is writable. This override is
evidence-based and survives app relaunches; it is not generalized to all
built-in or Apple devices. Unmute restores the saved volume and clears the
ignored native flag before reporting active.

Persist the resulting restoration snapshot by UID and channel signature. On a
restart while fallback-muted, the snapshot selects the effective mechanism so
the user can restore the original value. After restoration, retain the runtime
override for the app session; a later process may probe native stability again.

## Consequences

- The observed default device mutes reliably in 42.14 ms, inside the 100 ms P95
  operation target.
- Capability UI can distinguish advertised native support from the mechanism
  actually selected for reliable control.
- A stable native control adds 35 ms before success, trading small latency for a
  much stronger privacy guarantee.
- Devices with unstable native mute and no writable volume remain failed or
  unsupported rather than receiving a false muted state.
- The two observed built-in UIDs no longer receive a successful `mutedNative`
  result, even when their native flag remains set.
