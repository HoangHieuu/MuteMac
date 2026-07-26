# SPEC Acceptance Status

This is the evidence index for `SPEC.md`; it does not replace the specification.

Legend:

- **Verified** — executable or directly observed evidence passed locally.
- **Implemented** — code and focused automated proof pass; the external hardware,
  permission, lifecycle, or elapsed-time observation is still required.
- **Blocked** — release-owner assets, policy, hardware, publication, or elapsed
  time are unavailable; no pass is claimed.

## Phase 0 — Core Audio feasibility

| Story | Criteria coverage and evidence | Status |
|---|---|---|
| 0.1 Detect controlled input | `micmute-probe list/status` displayed name + UID, followed the actual default, excluded output-only devices via positive input-channel layout, opened no audio API, and capability discovery performed no writes. Integration test asserts UID uniqueness and input channels. | **Verified** |
| 0.2 Detect capabilities | HAL queries native controls and enumerates every input-scoped AudioStream with direction, starting channel, channel count, terminal type, current active bit, and writability. Once a device is identified as an input, descriptor failures propagate instead of silently omitting it. | **Verified** in code and live enumeration |
| 0.3 Native mute | Mock and live native devices prove device-level mute/unmute, read-back failure, idempotency, and stability. The policy now prefers `kAudioDevicePropertyMute` for every writable input, matching Mic Drop. The two built-in inputs pass direct native round-trips, same-device external-recorder synthetic-signal A/B, and a packaged-app active → muted → active run; the Continuity input has no native control and is explicitly unsupported. | **Verified** on connected native-capable inputs |
| 0.4 Explicit-provider stream compatibility / legacy recovery | Legacy transaction tests cover exact topology-keyed state capture/restoration and migration. Ordinary writable `kAudioStreamPropertyIsActive` is rejected because it is not a cross-process privacy guarantee; no production Core Audio device provider opts into this compatibility path. | **Recovery implemented; no Core Audio provider enabled** |
| Phase completion | Native round-trips and packaged cross-process acoustic proof pass for the two built-in inputs. Continuity is proved unsupported; Bluetooth, USB, aggregate, and named virtual hardware remain unavailable/incomplete, and the compatibility matrix records that honestly. | **Blocked** on remaining hardware matrix |

## Phase 1 — Toggle MVP

| Story | Criteria coverage and evidence | Status |
|---|---|---|
| 1.1 Global toggle | Native hot-key registration succeeds locally without Input Monitoring; modifier mapping, press/repeat/release suppression, and direct native-event callback delivery pass tests. Router/controller prove serialized native read-back results and failures. Physical Command-E drove the packaged app through active → muted → active while an external recorder stayed open. A packaged latency/P95 sample remains pending. | **Implemented** |
| 1.2 Menu control | Native UI manual action muted/restored the live default without shortcut permission; unsupported state disables action and explains why; read-back precedes model update. | **Verified** |
| 1.3 Verified state | Distinct icons/text/VoiceOver labels, device and mechanism appear in menu/settings. Real unstable-native listener changed state authoritatively; unknown/failures use warnings. | **Verified** |
| 1.4 Overlay | Nonactivating pointer-display AppKit panel shows success/error/device, follows verification, auto-dismisses, extends errors, ignores mouse, has AX label, and respects Reduce Motion. Placement is centered and clamped to intersected physical, visible, and notch-safe bounds; simulated hidden-menu-bar, negative-origin, narrow-display, and live main-screen containment tests pass. Real action exercised it; physical multi-display remains external. | **Implemented** |
| 1.5 Startup preservation | Startup completes a read-only state/capability refresh before installing audio observers, rereads to close the registration race, and only then enables authorized shortcuts. Tests prove startup and observer registration perform no writes; real launch reflected actual active state. Cached state never drives startup. | **Verified** |
| Phase completion | Core tests and real manual toggle pass. Eight-hour crash-free elapsed run has not occurred. | **Blocked** on 8-hour evidence |

## Phase 2 — Hold and shortcut customization

| Story | Criteria coverage and evidence | Status |
|---|---|---|
| 2.1 Hold to mute | State machine covers initially active/muted, only-successful restore, repeat suppression, UID-bound restoration, lost key-up watchdog, sleep/screen-lock/termination recovery, external enforcement, and stale-layout rejection. Hold enforcement now re-applies the native device mute when a client or driver changes it. Real cross-app hold and packaged-app acoustic verification await permission/test setup. | **Implemented** |
| 2.2 Customize shortcuts | Separate recorders accept Command, Option, Control, or Shift with letters, numbers, punctuation, arrows, navigation keys, keypad keys, and F1–F20. An AppKit regression test proves `⌘E` is captured before menu key-equivalent handling; native registration and callback delivery pass without Input Monitoring; duplicate/unsupported rejection, advisory conflict warnings, immediate update, reset, Test buttons, and recorder accessibility also pass. | **Verified** except final physical cross-app observation |
| 2.3 Missing permission | Toggle now registers without permission. Local launch without Input Monitoring explains only the unavailable hold shortcut while retaining verified mic state and manual control. `CGPreflightListenEventAccess` gates hold-listener creation; polling/activation/wake recheck. No Accessibility API/request exists. Hold grant/revoke recovery still needs a user-approved system test. | **Implemented** |
| Phase completion | State-machine, lost-key-up, permission mapping, persistence, and privacy audit pass. Cross-app key events remain external. | **Implemented** |

## Phase 3 — Device switching and selection

| Story | Criteria coverage and evidence | Status |
|---|---|---|
| 3.0 All system inputs | All System Inputs is the default and migration preserves explicit pinned selection. Aggregate tests combine native-capable and explicitly unsupported devices, restore legacy UID/topology state, and withhold success for any unsupported/failing input. The packaged app muted/restored both connected native-capable inputs and named Continuity as unsupported; the built-in recorder path reached all-zero PCM under mute. Physical hot-plug remains pending. | **Implemented** |
| 3.1 Follow default | The selectable follow-default mode retains listeners, capability refresh, write-free unmuted switching, logically-muted transfer, safe legacy gain-snapshot restore, debounce/cancellation, and transition serialization with focused tests. Failed/unavailable previous-device restoration retains its snapshot and appears as a warning on the otherwise verified new-device state. Real rapid hardware switching is pending. | **Implemented** |
| 3.2 Pin microphone | Audio picker lists live inputs by name, stores UID, menu/model identify pinned device, and controller ignores default changes in pinned mode. Mock proof passes. | **Implemented** |
| 3.3 Pinned disconnect | Missing UID maps to disconnected, disables action, never selects another device, and topology listeners re-resolve/reinspect the same UID and its changed capabilities on reconnect. Focused proof passes; physical reconnect is pending. | **Implemented** |
| 3.4 Mechanism explanation | Audio settings list every connected input and its selected mechanism in aggregate mode. Current settings distinguish advertised native/volume properties from the selected `Native mute` policy, show verified state, and explain that minimum input gain and stream activity are not hardware mute. Legacy records remain restore-only. Unsupported and partial-system explanations are implemented. | **Verified** |
| Phase completion | Built-in/default path and multi-channel simulation pass. Bluetooth/USB/virtual, physical rapid reconnect, and real multi-channel interface are unavailable. | **Blocked** on hardware matrix |

## Phase 4 — Complete native experience

| Story | Criteria coverage and evidence | Status |
|---|---|---|
| 4.1 Onboarding | Five visually/AX-inspected steps cover system-vs-meeting mute, current device/compatibility, permission, privacy/offline, separate shortcuts, verified test, reopen action, and no unnecessary permission. | **Verified** |
| 4.2 Launch at Login | `SMAppService.mainApp` registered in the real app, UI reflected on, unregister succeeded, UI returned off, and no helper is used. Startup preservation is shared with normal launch. Actual logout/login startup remains pending. | **Implemented** |
| 4.3 Feedback | Overlay/sound/detailed-error settings apply live, sound defaults off, errors remain visible, and Reduce Motion branches to no fade. | **Verified** in code/UI; Reduce Motion manual check pending |
| 4.4 Privacy | Offline settings state no audio/analytics/key storage, show permission, and provide manual hashed diagnostics export. The logger enforces its technical-field allowlist and tests discard typed text, URLs, and window titles. Privacy manifest/source/binary audits pass. | **Verified** |
| Phase completion | Onboarding/settings accessibility tree and visible UI were inspected. Full VoiceOver session, Launch at Login logout/login, and upgrade install remain external. | **Implemented** |

## Phase 5 — Reliability and hardening

| Story | Criteria coverage and evidence | Status |
|---|---|---|
| 5.1 Sleep/wake | Workspace notifications recover hold, transactionally recreate audio/shortcut listeners, re-resolve the device, and reread physical state without applying cached state. Live Core Audio listener registration/cleanup is non-mutating; physical sleep/wake/screen-lock remains pending. | **Implemented** |
| 5.2 Device failures | Actor serialization, UID-tagged results, device states, cancellation/debounce, restoration association, reconnect inspection, and no-success-on-failure have tests. Physical Bluetooth/USB loss pending. | **Implemented** |
| 5.3 Preserve state | Native mute needs no volume snapshot; atomic user-only persistence remains for legacy stream/volume recovery. Original active bits are keyed by UID plus stable topology rather than transient stream ID. Tests cover repeated native mute, native read-back failure, legacy migration, rollback, remapped-ID restart, exact mixed-active restore, partial restore/retry, and topology rejection. Packaged-app force-quit and coreaudiod-restart recovery remain pending. | **Implemented** |
| 5.4 Long sessions | 10,000 simulated hold transitions pass and diagnostics/listeners are bounded. The checked-in liveness/CPU/RSS/physical-footprint monitor passed a short rehearsal; menu-bar-only sampling measured 0.0% CPU and a 23.31 MB physical footprint. A real 24-hour session, growth analysis, repeated Bluetooth reconnect, and degradation measurement have not run. | **Blocked** on elapsed/hardware proof |
| Phase completion | Software recovery paths pass; physical lifecycle and long-duration gates remain. | **Blocked** |

## Phase 6 — Public release

| Story | Criteria coverage and evidence | Status |
|---|---|---|
| 6.1 Trusted release | Release bundle builds and passes strict ad-hoc signature validation. The versioned Apple Silicon ZIP was integrity-tested and its SHA-256 verifies locally. Developer ID signing, notarization, stapling, clean-Mac Gatekeeper install, and publication require owner credentials/release action. | **Blocked** |
| 6.2 Privacy audit | Source includes no recording, speech, network-client, analytics, telemetry, or automatic crash API; the built binary links no recording/network/speech/web framework; manifest tracking/data declarations are checked; the event router and diagnostic allowlist have focused proof. The real app also completed a settings/hold/restore session under a process sandbox denying all network access. A public source URL remains an owner publication action. | **Implemented** |
| 6.3 Contribute | README, overview, architecture, build, permission, compatibility, contribution, conduct, issue templates, security, CI, and release docs exist. A specific license requires owner selection. | **Blocked** on license |
| 6.4 Known limitations | Native-driver support, macOS Dictation/Siri overrides, unsupported inputs, client auto-switch/reinitialization, meeting indicators, default vs pinned, duplex/aggregate coupling, hardware gaps, and legacy gain attenuation are documented. | **Verified** |
| Phase completion | No signed/notarized artifact is published and unavailable hardware/long-run gates remain. | **Blocked** |

## Final product definition

All fifteen user-visible capabilities in section 19 are implemented in source.
Items depending on global permission, unavailable hardware, login/logout,
multi-display, long elapsed time, owner license choice, Apple credentials, and
public release remain explicitly unverified. The previous aggregate-zero claim
is withdrawn because scalar `0` maps to only `-12 dB` on the built-in input.
The two built-in inputs now select native device mute and pass direct selector
read-back/stability plus an external-recorder synthetic-signal A/B; `Hieu
Microphone` via Continuity Capture is explicitly unsupported because it has no
device-level mute. A packaged-app cross-process recording test remains a
release-gate confirmation; no broader hardware claim is made.
