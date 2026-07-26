# Product Behavior

MicMute is a macOS 15+ menu-bar utility that controls Core Audio input devices
at the system layer. It is offline and does not integrate with meeting
applications.

## Controlled device

- **All System Inputs** is the initial and recommended mode. Every connected
  writable input is muted and verified independently so an application cannot
  bypass mute by selecting a non-default device. An unsupported input produces
  an explicit partial failure instead of a safe-state claim.
- **Follow System Default** controls the current macOS default. A default-device
  change is detected through Core Audio listeners.
- **Pinned Microphone** stores a persistent UID. Disconnection produces an
  explicit state; another input is never silently selected.
- Capability inspection is read-only. Output-only devices are excluded.

## Mute behavior

- **Toggle** (`Control-Option-M` by default) changes between verified active and
  verified muted.
- **Hold to mute** (`Control-Option-Space` by default) records the actual state,
  mutes only when initially active, and restores only what that hold changed.
- Either shortcut can use Command, Option, Control, or Shift with letters,
  numbers, punctuation, arrows, navigation keys, keypad keys, or F1–F20.
  Common macOS/application conflicts remain saveable but show a warning.
- Toggle uses native global hot-key registration and works without Input
  Monitoring. Hold-to-mute uses a listen-only event tap because release must be
  observed and therefore needs Input Monitoring.
- The menu action works without Input Monitoring permission.
- MicMute writes the input device's `kAudioDevicePropertyMute` flag first. This
  is a device-level Core Audio control below individual clients and is the same
  mechanism used by Mic Drop. Immediate and stable read-back are required
  before the UI can report `MUTED`.
- Stream-active transactions are retained only for an explicitly verified
  hardware-provider compatibility path and for restoring records written by an
  older build. The normal CoreAudio provider does not treat
  `kAudioStreamPropertyIsActive` as a cross-process privacy boundary.
- A device with no writable native mute (and no explicit provider proof) is
  `Unsupported`; minimum gain, default-device switching, and process-local mute
  APIs never earn a system-wide silence claim.
- Volume scalar zero is minimum device gain, not verified silence. Older volume
  snapshots remain restore-only recovery data and never produce a successful
  mute claim.
- In All System Inputs mode, snapshots and restoration remain independent per
  UID. A newly connected writable input is muted while toggle or hold mute is
  active; topology changes never create a momentary restore during a hold.

## Feedback

- The menu-bar icon continuously exposes active, muted, disconnected, missing,
  unsupported, permission-warning, or failed state.
- The menu identifies device, mode, mechanism, action, and current shortcuts.
- A nonactivating overlay appears after verified actions and stays longer for
  failures. It stays centered inside the pointer display’s visible/notch-safe
  bounds, does not become key, and respects Reduce Motion.
- Overlay state cards use explicit word-first states: green `LIVE`, red
  `MUTED`, and amber action-specific `MUTE FAILED` or `UNMUTE FAILED`. Verified
  and unverified safety copy keeps the result understandable without color.
- Optional sounds are disabled by default.

## Startup and recovery

Startup loads settings, resolves the device, reads physical native state, then
starts listeners and authorized shortcuts. No cached Boolean is trusted.
Normal shutdown restores an active hold but preserves toggle mute. Stream
metadata from the previous stream-first implementation is treated as pending
recovery, never as a new verified mute on an unsupported device. Explicit
Unmute clears native mute first and then restores the UID/topology-bound stream
snapshot; a partial restore or crash preserves the record and exposes Retry
Unmute. Legacy volume metadata remains restore-only.

## User surfaces

- Five-step onboarding: behavior, device, shortcuts, privacy/permission, test.
- Settings tabs: General, Shortcuts, Audio, Privacy.
- Launch at Login uses `SMAppService.mainApp` with no privileged helper.
- Local diagnostics export is always manually initiated.

For requirements and non-goals, [SPEC.md](../../SPEC.md) remains authoritative.
