# Decision: Make All System Inputs the Default Control Scope

Date: 2026-07-23

## Status

Accepted

## Context

Follow System Default controlled only one Core Audio endpoint. A browser or
communication application may select a different connected microphone, so the
menu could show a verified mute while that application continued receiving
voice from another device. The user explicitly requires one shortcut to mute
microphone input system-wide, not application-specific integration.

Core Audio exposes controls per input device/stream rather than one universal
kill switch. Some connected devices may expose no complete writable stream or
trustworthy native-mute control. Those devices cannot be safely described as
muted by an ordinary app-level write.

## Decision

All System Inputs is the default and recommended control mode. The controller
enumerates every alive input, selects and verifies a mechanism independently,
and stores restoration data by persistent UID/topology. Aggregate success is
reported only when every connected input is verified muted.

If at least one input is unsupported, disconnected with pending restoration, or
fails mutation/read-back, MicMute still silences all controllable inputs but
returns an explicit partial failure naming the input that may remain live. The
next toggle restores every change MicMute successfully applied. Follow System
Default and Pinned Microphone remain available as explicit narrower scopes.

During hold-to-mute, topology changes are handled without restoring the current
inputs first. During aggregate toggle mute, a newly connected writable input is
muted before the aggregate state is refreshed.

## Consequences

- Applications cannot bypass MicMute merely by selecting another controllable
  connected input.
- A connected unsupported virtual, aggregate, or physical device prevents the
  red verified `MUTED` presentation, even when all other inputs are silent.
- Stream-active restoration remains exact and crash-recoverable per
  UID/topology; legacy volume restoration remains available without a mute claim.
- Existing installations using Follow System Default migrate once to All System
  Inputs; an explicit pinned selection is preserved.
- Device changes can affect multiple recording workflows, so the Audio settings
  page lists the mechanism selected for each connected input.
