# Execution Plan: MicMute Full Implementation

Date: 2026-07-23

## Status

Active

## Outcome

Deliver a native, offline macOS menu-bar application that implements the
system-level microphone control contract in `SPEC.md`, with each acceptance
criterion linked to executable, observable, documented, or explicitly blocked
evidence.

## Context

- Product authority: `SPEC.md`
- Working agreements: `AGENTS.md`, `docs/WORKFLOW.md`
- Current repository state: generic Harness scaffold only; no application code
  existed when this plan began.
- Target environment: Apple Silicon, macOS 15+, Swift 6, SwiftUI/AppKit,
  Core Audio HAL, Core Graphics event monitoring, ServiceManagement, XCTest.

## Scope

In scope:

- A buildable macOS application bundle and repeatable local build/test scripts.
- Core Audio input discovery, UID-based selection, capability inspection,
  verified native device mute on every supported input, restore-only legacy
  stream/volume recovery, safe restoration, observation, and device-change
  handling.
- Toggle and hold-to-mute state machines, configurable global shortcuts,
  Input Monitoring permission handling, auto-repeat suppression, and recovery.
- Menu-bar UI, nonactivating multi-display overlays, settings, onboarding,
  launch at login, local privacy-safe diagnostics, and accessibility labels.
- Unit, simulation, integration, privacy, performance, and UI validation.
- Open-source, build, permission, architecture, compatibility, security, and
  release documentation.

Out of scope unless local authority/assets become available:

- Meeting-application integration and every item listed as a non-goal in the
  specification.
- P2 features such as Intel certification and localization.
- Publishing a GitHub release or notarizing with an Apple Developer identity
  without repository credentials and signing assets.
- Claiming hardware results for device categories not physically available.

## Approach

1. Establish the Swift package/app-bundle baseline and auditable architecture.
2. Build testable domain types and a serialized microphone-control engine using
   protocol boundaries before connecting real Core Audio.
3. Connect Core Audio discovery, property reads/writes/listeners, then prove
   enumeration and non-mutating capability detection on local devices.
4. Add shortcut monitoring and the state coordinator, including hold recovery,
   external changes, default switching, and pinned-device reconnection.
5. Add the native menu, overlays, settings, onboarding, login item, and local
   diagnostics around the same authoritative state model.
6. Expand automated proof, exercise a real built app, audit privacy/network
   surfaces, and map each SPEC criterion to its evidence or honest blocker.
7. Move this plan to `docs/plans/completed/` only when validation is current.

## Design Direction

- Subject: a privacy utility for people who need immediate certainty about
  every microphone macOS is exposing to applications.
- Palette: system-adaptive surfaces; Signal Green `#34C759` for verified active,
  Privacy Red `#FF453A` for verified muted, Caution Amber `#FF9F0A` for unknown
  or failed, Slate `#6E6E73` for secondary device metadata, and Ink `#1D1D1F`
  for high-contrast content. Color is never the only status signal.
- Type: San Francisco Display for state headlines, San Francisco Text for body
  copy, and monospaced digits only for diagnostic timings/identifiers.
- Layout: one compact state card leads each surface; controls follow in the
  order Status -> Device -> Shortcuts -> Feedback -> Privacy.
- Signature: a restrained concentric microphone-state ring whose solid center
  appears only after device read-back verification. This visual metaphor maps
  directly to the product's “no false safety” guarantee.
- Motion: one short state transition in the overlay, disabled under Reduce
  Motion; no ambient animation.

The design deliberately stays close to native macOS materials and controls.
Its distinctive element is verification status, not decorative chrome, which
keeps the utility fast, accessible, and credible.

## Risks And Recovery

- Core Audio device capabilities vary. Capability queries never mutate state;
  writes are followed by read-back and unsupported devices fail visibly.
- Volume fallback can strand volume at zero. Restoration snapshots are keyed by
  persistent device UID and channel layout, are never overwritten by repeated
  mute, and are applied only after identity/layout verification.
- Global event monitoring may lose permission or a key-up event. Manual menu
  control remains available, event taps are monitored/recreated, and active hold
  sessions have timeout/sleep/shutdown recovery.
- A pinned or default device can disappear mid-operation. Audio work is
  serialized and results carry the target UID so stale completions cannot alter
  the newly controlled device.
- Recovery: stop the app, run the documented restore diagnostic for a verified
  UID if necessary, and rebuild from source. No privileged helper or system
  extension is installed.

## Progress

- [x] Read `AGENTS.md`, all of `SPEC.md`, and `docs/WORKFLOW.md`.
- [x] Inventory the empty Harness scaffold, local toolchain, architecture
  constraints, applicable skills, and currently attached audio devices.
- [x] Scaffold and build the app bundle.
- [x] Implement and test Core Audio behavior.
- [x] Implement and test state/shortcut behavior.
- [x] Implement and test the full native experience.
- [x] Complete repository and release documentation.
- [x] Run the locally available automated, real-device, accessibility, privacy,
  and point-in-time performance proof.
- [x] Publish the final SPEC acceptance/evidence matrix, with unavailable
  external gates explicitly marked rather than inferred.
- [x] Complete the user-authorized All System Inputs default, aggregate
  verification, migration, UI, documentation, tests, live round trip, and
  rebuilt-app validation.
- [x] Replace false volume-zero and stream-first mute claims with native
  device-level mute parity, migrate legacy stream/gain snapshots into
  restore-only recovery, fail closed on unsupported inputs, and retain
  crash/rollback/topology guards. A packaged-app cross-process acoustic retest
  remains an explicit external gate.

## Decisions

- 2026-07-23: `SPEC.md` is authority for all externally observable defaults and
  behavior, including Control-Option-M toggle, Control-Option-Space hold,
  the original follow-system-default mode, disabled development login item,
  disabled sounds, and no meeting-app synchronization. The later explicit
  system-wide user requirement supersedes that original device-scope default.
- 2026-07-23: Use native frameworks only. This preserves offline behavior,
  reduces supply-chain surface, and makes the no-analytics/no-network claim
  directly auditable.
- 2026-07-23: Use a Swift Package for deterministic builds/tests and create the
  `.app` bundle with a repository script, avoiding an undeclared project-file
  generator dependency.
- 2026-07-23: Use Core Graphics listen-event access (Input Monitoring), not
  Accessibility automation, for key-down/key-up observation.
- 2026-07-23: Leave the specific open-source license unresolved until the
  repository owner selects its legal terms; the specification establishes
  open-source intent but does not authorize choosing MIT, Apache-2.0, GPL, or
  another materially different license.
- 2026-07-23: The user's explicit system-wide requirement supersedes the former
  future-only mute-all scope in `SPEC.md`. All System Inputs becomes the default;
  aggregate success requires every connected input, and unsupported inputs are
  named as partial failures.
- 2026-07-24: A live Core Audio inspection found that scalar input volume `0`
  on `BuiltInMicrophoneDevice` maps to only `-12 dB`, so scalar read-back proves
  minimum gain rather than silence. Mic Drop bundle inspection then confirmed
  that its cross-process mechanism is the public input-scope/main
  `kAudioDevicePropertyMute` flag. MicMute now uses that native flag whenever
  writable, rejects unproven stream-only devices, and migrates old stream
  snapshots on explicit Unmute.

## Validation

- Focused proof: XCTest suites for state transitions, hold recovery, shortcut
  validation, native capability strategy selection, legacy stream/volume
  snapshots/restoration, UID mapping, errors, and settings.
- Integration proof: non-mutating local Core Audio probe; controlled reversible
  write/read-back tests behind an explicit flag; app bundle launch; settings and
  menu interaction; sleep/wake and device notifications where reproducible.
- End-to-end proof: real application UI inspection and interaction through the
  macOS accessibility tree plus captured screenshots.
- Repository checks: `swift test`, release build, bundle validation, source
  privacy/network audit, 10,000-transition stress suite, and acceptance matrix.

## Result

MicMute is implemented as a native, offline menu-bar app and produces a valid
ad-hoc-signed application bundle. The current local check passed strict Swift
format lint, 87 XCTest cases (including 10,000 simulated hold transitions),
release bundle/signature/property-list validation, non-mutating live input
discovery, and the privacy audit. Hard mute now writes the same
device-level native mute selector used by Mic Drop and verifies immediate plus
stable read-back; scalar input gain and unproven stream activity are never used
as a new mute claim. The rebuilt probe passes native round-trips for the two
built-in inputs and reports the Continuity input unsupported.
The packaged application then passed an external-recorder active → muted →
active test through its real global shortcut: synthetic speech became
consecutive all-zero PCM during native mute and resumed after restore.

Subsequent completion auditing added persisted partial-restoration recovery,
retry-safe UI state, settings-payload migration, transactional listener setup,
strict startup sequencing, a diagnostic-field allowlist, source/manifest/binary
privacy checks, a versioned ZIP/checksum packager, and a 24-hour-capable resource
monitor. The local archive checksum and short monitor rehearsal passed; these do
not replace notarization or elapsed-time evidence.
Normal termination now owns and awaits in-flight audio/refresh tasks; a real
Hold Test followed immediately by Quit restored the microphone and cleared the
snapshot before process exit.
Bundle assembly now excludes the unused SwiftPM-generated resource wrapper and
ships one canonical, linted privacy manifest under `Contents/Resources`.
Recovery metadata now uses atomic, user-only Application Support JSON with
throwing persistence; failure or corrupt data prevents unsafe writes. Legacy
stream transactions persist their phase before mutation, verify stable
rollback/restore, and retain UID/topology records across interrupted writes.
Native-capable devices migrate those records on explicit Unmute, clearing the
native flag before restoring exact stream state; unproven stream snapshots
never become a verified mute.
A real settings/hold/restore session also passed while the application process
was launched under a deny-all-network sandbox; the final microphone read was
verified active and the recovery store remained empty with mode `0600`.
User-reported shortcut and overlay defects were then closed: the recorder now
captures Command key equivalents such as `⌘E` before AppKit menus, supports the
full SPEC key families plus reliable punctuation/navigation/keypad inputs, and
keeps advisory conflict warnings saveable. Overlay geometry now centers and
clamps against physical, visible, and notch-safe display bounds; simulated
multi-display geometry and this Mac’s live safe-frame containment pass.

The user then expanded the required control scope from one default/pinned input
to the system input set. All System Inputs is now the default, preferences
migrate once, every native-capable input is muted independently, and aggregate
success is withheld if any input is unsupported. Eighty-six tests pass. The
native probe writes/read-backs/restores the two built-in device mute flags;
Continuity is named unsupported rather than claimed silent.

The plan remains active because completing the entire specification requires
evidence that cannot be manufactured in this environment: granted/revoked
Input Monitoring, Bluetooth/USB/virtual/multichannel hardware, real disconnect
and lifecycle tests, multiple displays, logout/login, full VoiceOver review,
8- and 24-hour elapsed runs, an owner-selected open-source license, Developer
ID/notarization credentials, a clean-Mac Gatekeeper test, and public release.
The precise status of every criterion is maintained in `docs/ACCEPTANCE.md`.
