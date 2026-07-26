# Product Specification: System-Level Microphone Mute for macOS

**Working title:** MicMute
**Document type:** Product and Engineering Specification
**Initial platform:** macOS Sequoia 15 or later
**Initial hardware target:** Apple Silicon
**Distribution strategy:** Personal use and direct GitHub release first; potential Mac App Store release later
**License:** Free and open source
**Connectivity:** Fully offline
**Primary language:** English
**Product scope:** System-level microphone control only

---

# 1. Product Summary

MicMute is a lightweight macOS utility that allows users to mute or unmute their microphone from anywhere using configurable global keyboard shortcuts.

The application provides two independent shortcut modes:

1. **Toggle Mute**

   * Press once to mute.
   * Press again to unmute.

2. **Hold to Mute**

   * Hold the shortcut to temporarily mute.
   * Release the shortcut to restore the previous microphone state.

MicMute operates directly on macOS audio input devices through Core Audio.

It does not attempt to control or synchronize the mute buttons of Zoom, Google Meet, Discord, browsers, or other communication applications.

The system-level audio-device state is the single source of truth.

---

# 2. Problem Statement

Muting a microphone during meetings or voice calls often requires users to:

* Bring the meeting application to the foreground.
* Find the mute button.
* Remember different shortcuts for different applications.
* Repeat the process after switching microphones.
* Confirm whether the microphone is actually muted.

These actions create unnecessary friction and increase the risk of unintentionally transmitting audio.

MicMute provides one consistent shortcut that controls the microphone at the macOS audio-device level, regardless of which application is currently active.

---

# 3. Product Vision

Provide the simplest and most reliable way to control microphone privacy on macOS.

The product should behave like a native system utility:

* Available from any application.
* Immediately responsive.
* Visually clear.
* Independent of meeting platforms.
* Fully offline.
* Minimal in interface and resource usage.
* Transparent about device limitations.

---

# 4. Core Product Decision

MicMute will not synchronize with meeting applications.

It will not:

* Press the mute button in Zoom.
* Control Google Meet through browser automation.
* Control Discord’s internal mute state.
* Inspect active meetings.
* Use macOS Accessibility APIs to manipulate other applications.

This decision is intentional.

System-level mute is the actual audio-control mechanism. Meeting applications may continue to display their own “unmuted” indicators, but they should receive no audio from a microphone device that MicMute has successfully muted.

MicMute must communicate this behavior clearly to users.

Suggested onboarding explanation:

> MicMute controls your microphone at the macOS audio-device level. Communication applications may continue to display their own mute status, but they will not receive audio from a device that MicMute has successfully muted.

---

# 5. Goals

## 5.1 Primary Goals

* Mute and unmute every controllable connected macOS input device through global shortcuts.
* Support both toggle and hold-to-mute behavior.
* Automatically follow changes to the default input device.
* Allow the user to pin a specific input device.
* Display the current microphone state continuously in the menu bar.
* Show a temporary on-screen confirmation after each action.
* Preserve the existing microphone state when the app launches.
* Restore legacy input-level and stream state safely during migration or
  recovery.
* Provide clear errors when a device cannot be controlled.
* Start automatically when the user logs in.
* Operate fully offline.
* Collect no audio, keyboard content, analytics, or personal data.
* Support common physical, Bluetooth, USB, and virtual microphones.

## 5.2 Secondary Goals

* Provide a minimal native macOS settings window.
* Support multiple displays.
* Prepare the architecture for Intel Mac support.
* Prepare the UI for future localization.
* Provide a clean and auditable open-source codebase.
* Support direct distribution and future Mac App Store evaluation.

---

# 6. Non-Goals

The initial product will not:

* Synchronize with meeting applications.
* Detect whether the user is currently in a meeting.
* Record microphone audio.
* Analyze microphone audio.
* Display audio waveforms.
* Detect speech or voice activity.
* Transcribe speech.
* Control the camera.
* Mute speakers or system output.
* Route audio between devices.
* Create a virtual microphone driver.
* Modify application-specific microphone settings.
* Provide cloud synchronization.
* Provide user accounts.
* Send telemetry.
* Send automatic crash reports.
* Support Windows, Linux, iOS, or Android.
* Guarantee control over devices that expose no writable mute or volume properties.

---

# 7. Target Users

## 7.1 Primary Users

* Remote workers.
* University students attending online classes.
* Developers participating in voice calls.
* Streamers and content creators.
* Users who regularly switch between microphones.
* Privacy-conscious Mac users.
* Users who want one mute shortcut across all applications.

## 7.2 Typical Use Cases

* Muting during a Zoom call without opening Zoom.
* Temporarily muting while coughing.
* Muting while speaking to someone nearby.
* Muting before joining a meeting.
* Keeping the microphone muted while switching from the built-in microphone to AirPods.
* Controlling a USB microphone while another application is focused.
* Viewing microphone status from the menu bar.

---

# 8. Platform Requirements

## 8.1 Initial Platform

* Minimum operating system: macOS Sequoia 15.
* Initial processor support: Apple Silicon.
* Intel support may be evaluated after the Apple Silicon version is stable.

## 8.2 Input Device Categories

The application should support and test:

* Built-in MacBook microphones.
* AirPods.
* Bluetooth headsets.
* USB microphones.
* USB audio interfaces.
* Virtual audio devices such as BlackHole.
* Virtual audio devices such as Loopback.
* Aggregate devices.
* Multi-channel input devices.

## 8.3 Device Capability Limitation

Not every macOS input device exposes the same Core Audio controls.

A device may provide:

* A writable native mute property.
* Writable master input volume.
* Writable per-channel input volumes.
* Read-only properties.
* No controllable mute or volume properties.

MicMute must inspect device capabilities dynamically and must never assume that all devices can be muted using the same method.

---

# 9. Product Principles

## 9.1 System Audio State Is Authoritative

The Core Audio device state is the product’s source of truth.

The app must not report “Microphone Muted” unless it has successfully changed and verified the relevant audio-device state.

## 9.2 No False Safety

If a microphone cannot be controlled, MicMute must display an error or unsupported state.

It must not show a muted icon merely because a shortcut was pressed.

## 9.3 Minimal Permissions

The application should request only permissions required for global keyboard shortcuts.

The application must not request Accessibility permission because it does not control other applications.

The application should not request microphone-recording permission because it does not capture audio.

## 9.4 Explicit Device Scope

The user must always be able to determine which microphone MicMute controls.

The interface must display:

* Current input device.
* Device-control mode.
* Muting mechanism.
* Current verified state.
* Device compatibility status.

## 9.5 Preserve User State

The app must not unexpectedly mute an active microphone or unmute a muted
microphone during startup. A completed, device-UID-validated native-mute
transaction is an explicit user mute intent; if another client cleared the
device mute flag while MicMute was absent, startup may re-apply that native
mute after the normal read-back and stability proof.

An explicitly verified stream-provider transaction may also be restored by
UID/topology, but ordinary Core Audio stream activity is not treated as a
cross-process privacy boundary. Legacy stream snapshots are recovery metadata,
not proof that a microphone is muted.

It must preserve and respect ordinary changes made through macOS or another
audio utility, except while a hold-to-mute action or a retained native-mute
transaction is actively enforcing mute.

## 9.6 Offline by Design

All functionality must work without network access.

No network request should be required for:

* App startup.
* Shortcut handling.
* Device detection.
* Muting.
* Settings.
* Diagnostics.

---

# 10. Device Control Modes

MicMute must provide three device-control modes.

## 10.1 All System Inputs

This is the default and recommended mode.

MicMute enumerates every connected Core Audio input device and applies the safest verified muting mechanism available to each one. This prevents an application configured with a non-default microphone from bypassing the mute.

In this mode:

* Every controllable connected input is muted and read back.
* Any legacy recovery snapshots are stored and restored independently by
  persistent device UID.
* A newly connected controllable input is muted while system-wide toggle mute or hold-to-mute remains active.
* An unsupported or failed input produces an explicit partial-failure state.
* MicMute must not display a verified system-wide muted state unless every connected input is verified muted.

## 10.2 Follow System Default

MicMute controls whichever input device macOS currently identifies as the default input device.

When the default device changes:

* The UI must update automatically.
* The new device’s capabilities must be evaluated.
* The current logical mute state must be reapplied when appropriate.

## 10.3 Pinned Microphone

The user may select a specific input device.

In this mode:

* MicMute controls the selected device regardless of the macOS default.
* The menu bar shows the pinned device.
* If the device disconnects, MicMute shows a disconnected state.
* MicMute must not silently switch to another device.
* When the pinned device reconnects, MicMute resumes control.

---

# 11. Functional Requirements

## 11.1 Microphone State Model

The application must maintain one of the following states:

* `unmuted`
* `mutedNative`
* `mutedByStreamDeactivation`
* `mutedByVolumeFallback`
* `deviceDisconnected`
* `noInputDevice`
* `unsupportedDevice`
* `permissionRequired`
* `operationFailed`
* `unknown`

The state model must also track:

* Controlled device UID.
* Device display name.
* Device-control mode.
* Native mute capability.
* Input-stream topology and active-state writability.
* Master-volume capability.
* Per-channel volume capability.
* Stored pre-mute stream-active states or legacy volume-recovery values.
* Current shortcut interaction.
* Last verified device state.
* Last operation result.

---

## 11.2 Muting Strategy

MicMute must attempt muting in the following order.

### Strategy 1: Native Device Mute

When the input device exposes a writable
`kAudioDevicePropertyMute` property, write that device-level flag. It is below
individual Core Audio clients and is the same public mechanism used by the
Mic Drop reference app; changing only a stream-active bit or the macOS default
does not reliably stop an already-open Chrome/WebRTC client.

Procedure:

1. Enumerate the input device and verify the mute property is present and
   settable at input scope, main element.
2. Read the current native mute state.
3. Write the requested state.
4. Read it back immediately and again after a short stability dwell.
5. Report success only when both reads match the requested state. A failed or
   unstable read-back is an operation failure, never a muted claim.

Native mute is applied independently to every connected input in All System
Inputs mode. A driver that does not expose or honor the property remains
unsupported; volume attenuation is not substituted.

### Strategy 2: Explicitly Verified Stream Compatibility

`kAudioStreamPropertyIsActive` may be retained for a hardware provider that has
independent evidence that stream deactivation is honored by existing
cross-process clients. The normal Core Audio provider does not make that claim,
so a writable stream alone is **not** a production mute strategy. Its
UID/topology-bound transaction code remains available for legacy recovery.

When an explicitly verified provider opts in:

1. Enumerate the device's input streams and verify direction and writability.
2. Persist the device UID, exact topology signature, and every original active
   bit before the first write; AudioStream IDs must not be persisted.
3. Set every input stream inactive, wait for asynchronous application, and
   perform bounded stability reads.
4. On unmute, re-enumerate the same topology and restore every original active
   bit exactly. A conflict remains a restoring snapshot until verified.

Legacy stream snapshots on a native-capable device are migrated on explicit
Unmute by clearing native mute first and then restoring the saved topology.
Legacy snapshots on an unsupported device never earn a verified mute state.

### Legacy Recovery: Input Volume

Core Audio volume scalar `0` means the control's minimum supported gain. It does
not mean digital silence: the local built-in microphone maps scalar `0` to only
`-12 dB`. Master or per-channel volume may therefore attenuate captured speech
without muting it.

MicMute must not create new volume-zero mute snapshots or report minimum gain as
a verified mute. Snapshots created by older versions remain restore-only
recovery data: the UI must report that silence is unverified, retain the exact
UID/channel values, and offer a safe restoration action.

### Strategy 3: Unsupported Device

When writable native device mute (and any explicit stream compatibility proof)
is unavailable:

* Do not report the device as muted.
* Display an unsupported-device warning.
* Keep the menu bar in a warning state.
* Provide the device name and capability explanation.

---

## 11.3 Toggle Shortcut

MicMute must provide one configurable shortcut for toggling microphone state.

**Proposed default:** `Control + Option + M`

Behavior:

* When unmuted, pressing the shortcut mutes the controlled microphone.
* When muted, pressing the shortcut restores the microphone.
* Repeated keyboard auto-repeat events must be ignored.
* The shortcut must work while another application is active.
* The settings window does not need to be open.
* The resulting state must be verified before success feedback appears.

---

## 11.4 Hold-to-Mute Shortcut

MicMute must provide a separate configurable hold-to-mute shortcut.

**Proposed default:** `Control + Option + Space`

Behavior:

1. On shortcut key-down, record the current microphone state.
2. If the microphone is unmuted, mute it.
3. Keep the microphone muted while the shortcut remains held.
4. On key-up, restore the state recorded at key-down.
5. If the microphone was already muted, releasing the shortcut must leave it muted.
6. Auto-repeat key-down events must not create multiple hold sessions.
7. A lost key-up event must trigger safe recovery.

The toggle shortcut and hold shortcut must remain separate to avoid ambiguity between tap and hold behavior.

---

## 11.5 Shortcut Configuration

Users must be able to customize both shortcuts.

Supported inputs:

* Letter keys.
* Number keys.
* Arrow keys.
* Standard function keys where reliable.
* Command.
* Control.
* Option.
* Shift.

Unsupported inputs:

* Fn or Globe as the main trigger.
* Caps Lock.
* Mouse buttons.
* Modifier-only shortcuts.
* Media keys with inconsistent system behavior.

The application must warn when:

* Toggle and hold shortcuts are identical.
* The shortcut is reserved by macOS.
* The shortcut conflicts with a known common system shortcut.
* The shortcut cannot be registered.
* The shortcut is incomplete or unsupported.

Because macOS cannot reliably enumerate every shortcut registered by every application, conflict detection is advisory rather than absolute.

---

## 11.6 Global Shortcut Monitoring

The shortcut subsystem must:

* Register the toggle shortcut directly with macOS so it does not require broad keyboard monitoring.
* Detect both key-down and key-up events.
* Process only configured shortcut combinations.
* Ignore unrelated keyboard events.
* Never store typed text.
* Never log unrelated keys.
* Recover if the event listener is disabled.
* Re-register after sleep or wake when required.
* Expose permission status to the settings interface.

If the required keyboard-monitoring permission is unavailable:

* The registered toggle shortcut must remain available.
* Hold-to-mute must be disabled because reliable key-up observation is unavailable.
* Manual menu-bar mute must remain available.
* The application must show a clear hold-to-mute permission warning without hiding verified microphone state.
* The application must provide instructions for granting permission.

---

## 11.7 Active Device Detection

MicMute must observe:

* Default input-device changes.
* Device connections.
* Device disconnections.
* Device-property changes.
* External mute changes.
* External input-volume changes.

Devices should be identified by persistent UID rather than display name where available.

When the controlled device changes while unmuted:

* The new device keeps its existing state.
* MicMute updates its state model and UI.

When the controlled device changes while logically muted:

1. Restore the previous device if MicMute has a pending legacy recovery
   transaction and restoration is appropriate.
2. Read the new device’s current state.
3. Store its pre-mute values.
4. Apply mute to the new device.
5. Verify the result.
6. Update the UI.
7. Report a warning if the new device cannot be muted.

---

## 11.8 External State Changes

MicMute must observe changes made outside the app.

Examples:

* The user changes input volume in System Settings.
* Another utility changes the mute property.
* The default input device changes.
* AirPods disconnect.
* A USB audio interface becomes unavailable.

Outside a hold-to-mute session:

* Ordinary external input-volume changes are treated as authoritative.
* While MicMute reports a verified native mute, an external clear of the native
  device flag is treated as a mute bypass: MicMute re-applies the native flag
  and retains any legacy recovery record for the user's explicit Unmute action.
* A legacy stream snapshot is never re-presented as a verified mute unless an
  explicitly verified provider owns that stream path.
* The menu bar must update to match the observed state or expose a retryable
  transaction failure; it must never display a verified mute after failed
  read-back.

During a hold-to-mute session:

* MicMute should continue enforcing temporary mute.
* An external attempt to unmute may be overridden until the hold shortcut is released.

---

## 11.9 Menu Bar Interface

MicMute must remain available from the macOS menu bar.

### Menu Bar States

* Microphone active.
* Microphone muted.
* Device disconnected.
* No input device.
* Unsupported device.
* Permission required.
* Operation failed.

### Menu Bar Content

The menu should display:

* Current verified microphone state.
* Controlled input device.
* Device-control mode.
* Muting mechanism:

  * Native mute.
  * Explicitly compatible input-stream control.
  * Legacy master/per-channel recovery.
  * Unsupported.
* Mute or Unmute action.
* Toggle shortcut.
* Hold-to-mute shortcut.
* Open Settings.
* Quit MicMute.

### Accessibility Requirements

* Icons must have VoiceOver labels.
* Status must not depend only on color.
* Menu items must be keyboard accessible.

---

## 11.10 On-Screen Overlay

A temporary overlay must appear after microphone actions.

### Successful Operation

The overlay should display:

* Microphone or muted-microphone icon.
* “Microphone On” or “Microphone Muted.”
* Controlled device name.

### Failed Operation

The overlay should display:

* Warning icon.
* Short error explanation.
* Device name.
* A clear indication that mute was not verified.

### Overlay Behavior

* Appear without activating the application.
* Never steal keyboard focus.
* Appear on the display containing the pointer or active application.
* Support multiple displays.
* Appear quickly after the action.
* Disappear automatically.
* Remain visible longer for errors.
* Respect Reduce Motion.
* Remain usable with VoiceOver.

---

## 11.11 Optional Sound Feedback

The app may provide local feedback sounds.

Requirements:

* Disabled by default.
* Separate sounds for mute and unmute.
* Configurable in Settings.
* Visual feedback remains available when sounds are disabled.
* Sounds must not require microphone access.
* Error feedback must remain visible even when sounds are disabled.

---

## 11.12 Settings Window

MicMute must include a minimal native settings window.

### General

* Launch at Login.
* Show on-screen overlay.
* Play feedback sounds.
* Show detailed error overlays.
* Reopen onboarding.

### Shortcuts

* Configure toggle shortcut.
* Configure hold-to-mute shortcut.
* Reset shortcuts to defaults.
* Display shortcut conflict warnings.
* Test each shortcut.

### Audio

* All System Inputs.
* Follow System Default.
* Pin a specific microphone.
* Display available input devices.
* Display current device state.
* Display device capability.
* Display muting mechanism.
* Refresh device list.

### Privacy

* State that no audio is recorded.
* State that no network requests are made.
* State that unrelated keyboard input is not stored.
* Display required permission status.
* Provide a local diagnostics export action.

---

## 11.13 Launch at Login

The app must support automatic startup after the user signs in.

Requirements:

* User-controlled setting.
* Disabled by default during development.
* The UI must reflect actual registration state.
* Disabling the option must unregister the login item.
* No privileged helper should be installed.
* Startup must preserve the current microphone state.
* Startup failure must not change microphone state.

---

## 11.14 Startup Behavior

On launch, MicMute must:

1. Load user settings.
2. Resolve the controlled input device.
3. Read the actual device state.
4. Detect device capabilities.
5. Display the actual state.
6. Start Core Audio observers.
7. Register shortcuts when permission is available.
8. Preserve the existing microphone state.

The application must not infer a mute or unmute from a cached Boolean. A
device-UID-validated completed native-mute transaction may be re-applied at
startup if another client cleared the device flag while MicMute was absent, and
the same read-back/stability proof is required as for an interactive action.
An explicitly verified stream-provider transaction may be recovered by its
UID/topology; an ordinary legacy stream snapshot must be surfaced as pending
recovery rather than a verified mute.

---

## 11.15 Shutdown Behavior

On normal exit:

* Do not force the microphone to a predefined state.
* If a hold-to-mute action is active, restore the state recorded before the hold.
* Preserve a normal toggle-mute state.
* Store only settings and safe restoration metadata.
* Stop event listeners cleanly.

On abnormal termination:

* The next startup must inspect the real device state.
* The app must not assume that a cached Boolean remains accurate; any
  re-application must use a UID/topology-validated transaction snapshot.
* Stale restoration metadata must not overwrite current user settings without
  verification.

---

## 11.16 Error Handling

The application must distinguish between:

* Keyboard-monitoring permission missing.
* No input device found.
* Controlled device disconnected.
* Native mute unavailable.
* Master volume unavailable.
* Per-channel volume unavailable.
* Device unsupported.
* Core Audio write failed.
* State verification failed.
* Shortcut registration failed.
* Stored volume restoration failed.
* Event listener disabled.

Every error should communicate:

* What failed.
* Which device was affected.
* Whether the microphone is currently muted, active, or unknown.
* What the user can do next.

The app must never show a successful muted state when verification has failed.

---

# 12. Privacy and Security Requirements

* No microphone audio may be recorded.
* No microphone audio may be analyzed.
* No speech data may be processed.
* No unrelated keyboard events may be stored.
* No network analytics may be included.
* No telemetry SDK may be included.
* No user account may be required.
* No settings may be synchronized through a cloud service.
* Diagnostic logs must remain local.
* Diagnostic export must be manually initiated.
* Logs must not contain typed text.
* Logs must not contain meeting titles.
* Logs must not contain browser URLs.
* Logs must not contain application content.
* Permissions must be documented in the repository.
* The app should function when outbound network access is blocked.

---

# 13. Recommended Technical Architecture

## 13.1 Technology Stack

* Language: Swift.
* User interface: SwiftUI.
* AppKit integration where required.
* Audio control: Core Audio Hardware Abstraction Layer.
* Global shortcuts: native hot-key registration for toggle; Core Graphics event monitoring for hold key-down/key-up.
* Menu bar: `MenuBarExtra` or `NSStatusItem`.
* Launch at Login: ServiceManagement.
* Settings persistence: `UserDefaults`.
* Testing: XCTest.
* Logging: OSLog with privacy-safe fields.

## 13.2 Core Components

### AppCoordinator

Responsibilities:

* Application lifecycle.
* Component initialization.
* Startup and shutdown recovery.
* Routing between the menu bar and settings window.

### AudioDeviceManager

Responsibilities:

* Enumerate input devices.
* Resolve the system default device.
* Resolve the pinned device.
* Detect connections and disconnections.
* Read device capabilities.
* Observe property changes.

### MicrophoneController

Responsibilities:

* Apply and verify device-level native mute.
* Restore complete input-stream topologies only for an explicitly verified
  provider or legacy recovery.
* Restore legacy master/per-channel volume snapshots without treating them as mute.
* Store original stream-active states before an explicit-provider write or
  legacy migration.
* Restore exact original values.
* Verify resulting device state.

### MicrophoneStateStore

Responsibilities:

* Maintain authoritative application state.
* Publish updates to the UI.
* Serialize state transitions.
* Resolve external state changes.
* Track active hold sessions.

### ShortcutManager

Responsibilities:

* Register configured shortcuts.
* Detect key-down and key-up.
* Ignore auto-repeat.
* Validate shortcut combinations.
* Recover lost event listeners.
* Detect lost key-up scenarios.

### OverlayController

Responsibilities:

* Display nonactivating overlays.
* Select the correct display.
* Display success, warning, and error states.
* Respect accessibility preferences.

### PermissionManager

Responsibilities:

* Determine whether global shortcut monitoring is available.
* Expose permission status.
* Guide users to the relevant System Settings location.
* Recheck status after returning to the app.

### SettingsStore

Responsibilities:

* Store shortcut configuration.
* Store device-control mode.
* Store pinned-device UID.
* Store overlay and sound preferences.
* Store Launch at Login preference.

### DiagnosticLogger

Responsibilities:

* Record bounded technical events.
* Exclude private content.
* Redact device information where appropriate.
* Generate a manually exportable report.

---

# 14. Performance and Reliability Requirements

* Mute operation P95 latency: less than 100 milliseconds.
* Overlay appearance P95 latency: less than 150 milliseconds.
* Device-change detection: less than 500 milliseconds.
* Menu bar state update: less than 500 milliseconds.
* Idle CPU target: less than 0.5%.
* Idle memory target: less than 75 MB.
* Prefer Core Audio property listeners over frequent polling.
* The shortcut callback must avoid blocking UI work.
* Device operations must be serialized.
* Repeated shortcut events must not create race conditions.
* Event monitoring must recover after sleep and wake.
* Bluetooth reconnects must not crash the app.
* Device disconnection during mute must not corrupt restoration data.
* Legacy volume recovery must not leave devices permanently at minimum gain
  because of temporary hold behavior.

---

# 15. Delivery Phases, User Stories, and Acceptance Criteria

## Phase 0 — Core Audio Feasibility

### Objective

Validate the system-level muting approach across representative devices before building the full user interface.

### User Story 0.1 — Detect the Controlled Input Device

**As a user, I want the app to identify the microphone it controls so that the correct device is muted.**

#### Acceptance Criteria

* Given an active default input device, the prototype displays its name and UID.
* When the default device changes, the prototype detects the new device.
* The prototype distinguishes input devices from output-only devices.
* The prototype does not capture microphone audio.
* Device capability detection completes without changing device state.

### User Story 0.2 — Detect Device Capabilities

**As a user, I want the app to understand what controls my microphone supports so that it selects a safe muting method.**

#### Acceptance Criteria

* The prototype detects whether native mute exists.
* The prototype detects whether native mute is writable.
* The prototype enumerates every input stream and whether its active state is writable.
* The prototype detects whether master input volume is writable.
* The prototype detects writable per-channel volumes.
* The capability result is stored separately for each device UID.
* Unsupported devices are identified explicitly.

### User Story 0.3 — Validate Native Mute

**As a user, I want supported microphones to use native mute so that muting is direct and reversible.**

#### Acceptance Criteria

* The prototype can mute a device that exposes writable native mute.
* The prototype can unmute the device.
* Each write operation is followed by read-back verification.
* Failed verification is reported as an error.
* Repeated mute commands are idempotent.

### User Story 0.4 — Validate Explicit Stream Compatibility

**As a device-provider integrator, I want MicMute to support a proven
cross-process stream-control path without presenting unverified stream changes
as privacy protection.**

#### Acceptance Criteria

* A provider is allowed to opt in only when independent cross-process evidence
  shows that stream deactivation reaches existing recording clients.
* Every input stream is identified and disabled for that opted-in provider.
* Original active bits are stored by device UID and stable topology, not transient stream ID.
* Unmute restores the original active bits exactly.
* Repeated mute commands do not overwrite original stream state.
* Forced termination recovery is tested.
* A writable stream on an ordinary Core Audio device is not treated as proof of
  system-wide silence.
* A legacy stream snapshot can be restored without being presented as a
  verified mute state.
* Unsupported devices are not falsely marked as muted.
* Legacy volume snapshots remain safely restorable but never appear as verified
  mute.

### Phase Completion Criteria

* Built-in microphone tested.
* One Bluetooth device tested.
* One USB microphone or interface tested.
* One virtual device tested.
* A capability matrix is documented.
* No unresolved blocker prevents built-in microphone control.

---

## Phase 1 — Core Toggle-Mute MVP

### Objective

Deliver a usable menu bar application with verified system-level toggle mute.

### User Story 1.1 — Toggle the Microphone Globally

**As a user, I want to press one shortcut to mute or unmute my microphone from any application.**

#### Acceptance Criteria

* Pressing the default shortcut while unmuted mutes the controlled device.
* Pressing it while muted restores the device.
* The shortcut works while another application is active.
* Auto-repeat does not cause repeated toggles.
* The resulting state is verified.
* Failed verification produces an error.
* The operation meets the defined latency target.

### User Story 1.2 — Control the Microphone from the Menu Bar

**As a user, I want a manual menu-bar control so that I can mute the microphone without using a shortcut.**

#### Acceptance Criteria

* The menu contains a Mute or Unmute action.
* Selecting the action changes the controlled device state.
* The result is verified before the menu state updates.
* Manual control works when global shortcut permission is unavailable.
* Unsupported devices disable the mute action and show an explanation.

### User Story 1.3 — View the Verified Microphone State

**As a user, I want to see the current state in the menu bar so that I know whether audio can be transmitted.**

#### Acceptance Criteria

* Muted and unmuted states use distinct icons.
* The menu displays the controlled device name.
* The menu displays the muting mechanism.
* External changes update the menu.
* Unknown states display a warning instead of assuming muted or unmuted.
* Icons include accessible labels.

### User Story 1.4 — Receive On-Screen Feedback

**As a user, I want immediate visual confirmation so that I know whether the command succeeded.**

#### Acceptance Criteria

* A mute overlay appears after successful muting.
* An unmute overlay appears after successful unmuting.
* Error overlays clearly indicate failure.
* The overlay does not steal focus.
* The overlay disappears automatically.
* The overlay includes the controlled device name.
* Success is not displayed before verification.

### User Story 1.5 — Preserve State at Startup

**As a user, I want the app to preserve my existing microphone state when it starts.**

#### Acceptance Criteria

* Starting the app does not automatically mute an active microphone when no
  retained, verified MicMute native transaction exists.
* Starting the app does not automatically unmute a muted microphone.
* A retained, device-UID-validated native transaction may re-mute a device
  whose mute flag another client cleared while MicMute was absent.
* An explicitly verified provider stream transaction may be recovered by
  UID/topology; a legacy stream record never creates a verified mute claim.
* The initial menu state reflects the actual device state.
* Cached logical state does not override the real device state.
* Startup errors do not change audio settings.

### Phase Completion Criteria

* Toggle mute works on the built-in microphone.
* Manual menu-bar mute works.
* State reporting is verified.
* Overlay feedback is complete.
* The app runs for eight hours without a crash.
* Core state transitions are covered by unit tests.

---

## Phase 2 — Hold-to-Mute and Shortcut Customization

### Objective

Add temporary muting and configurable shortcuts.

### User Story 2.1 — Temporarily Mute While Holding a Shortcut

**As a user, I want to hold a shortcut for temporary privacy and restore my previous state when I release it.**

#### Acceptance Criteria

* Holding the shortcut while unmuted mutes the microphone.
* Releasing it restores the previous unmuted state.
* Holding it while already muted leaves it muted after release.
* Auto-repeat does not create multiple hold sessions.
* Releasing the shortcut while another application is active restores state.
* Lost key-up recovery is implemented.
* Sleep or screen lock during a hold does not corrupt the previous state.
* The app does not restore an incorrect stale volume.

### User Story 2.2 — Customize Global Shortcuts

**As a user, I want to choose shortcuts that fit my workflow.**

#### Acceptance Criteria

* Toggle and hold shortcuts are configured separately.
* Unsupported keys cannot be saved.
* Duplicate MicMute shortcuts cannot be saved.
* Known system conflicts produce a warning.
* Shortcut changes apply without restarting.
* A reset-to-default action is provided.
* The settings window allows each shortcut to be tested.

### User Story 2.3 — Handle Missing Shortcut Permission

**As a user, I want clear instructions when hold-to-mute cannot work.**

#### Acceptance Criteria

* Missing permission is detected.
* The menu explains that hold-to-mute is unavailable without replacing the verified microphone state.
* Settings explain why permission is needed.
* A recovery action opens the relevant System Settings section when possible.
* Manual menu-bar mute remains functional.
* Hold shortcut monitoring resumes after permission is granted.
* Toggle remains globally registered without permission.
* The app does not request Accessibility permission.

### Phase Completion Criteria

* Both shortcut modes pass state-machine tests.
* Lost key-up behavior is tested.
* Permission-denied behavior is tested.
* Shortcut configuration persists across restarts.
* No unrelated keyboard input is logged.

---

## Phase 3 — Device Switching and Device Selection

### Objective

Support system-wide input control, dynamic hardware changes, and explicit microphone selection.

### User Story 3.0 — Mute Every System Input

**As a user, I want one shortcut to silence every controllable microphone so that an application cannot bypass mute by selecting a different input.**

#### Acceptance Criteria

* All System Inputs is the initial and recommended mode.
* Every connected input is evaluated independently by persistent UID.
* Mute is applied and read back on every controllable input.
* Exact fallback volumes are restored independently across relaunches.
* A newly connected input is muted while system-wide mute remains active.
* Any unsupported, disconnected-with-pending-restore, or failed input prevents a verified system-wide muted state.
* The error identifies inputs that may remain live.

### User Story 3.1 — Follow the System Default Microphone

**As a user, I want MicMute to follow the default input device automatically.**

#### Acceptance Criteria

* All System Inputs is enabled initially; Follow System Default remains selectable.
* Changing the macOS default input updates MicMute.
* The new device’s capabilities are evaluated.
* If MicMute is logically muted, mute is applied to the new device.
* The previous device’s fallback volume is restored when appropriate.
* The app does not crash when devices change rapidly.

### User Story 3.2 — Pin a Specific Microphone

**As a user, I want to select a specific microphone so that MicMute controls it regardless of the system default.**

#### Acceptance Criteria

* The Audio settings page lists available input devices.
* The user can select a device by display name.
* The device is stored using its persistent UID.
* The menu bar identifies the pinned device.
* Changing the system default does not change the pinned device.
* The app does not silently select another device.

### User Story 3.3 — Handle a Disconnected Pinned Device

**As a user, I want a clear warning when my selected microphone disconnects.**

#### Acceptance Criteria

* Device disconnection is detected.
* The menu bar displays a disconnected state.
* The mute action is disabled or fails clearly.
* MicMute does not control another device automatically.
* Reconnecting the same device restores control.
* Device capability information is refreshed after reconnection.

### User Story 3.4 — Understand the Muting Mechanism

**As a user, I want to know how MicMute controls my device so that I understand its limitations.**

#### Acceptance Criteria

* Settings display Native Mute when used.
* Settings display explicitly compatible input-stream control when used.
* Settings distinguish master and per-channel legacy recovery.
* Unsupported devices display an explanation.
* Legacy gain recovery is not described as hardware mute.
* The current verified state is displayed.

### Phase Completion Criteria

* Built-in microphone switching passes testing.
* AirPods or another Bluetooth microphone passes testing.
* One USB microphone or interface passes testing.
* One virtual device passes testing.
* Rapid connect and disconnect scenarios pass testing.
* Multi-channel restoration passes testing.

---

## Phase 4 — Settings, Onboarding, and Launch at Login

### Objective

Create a complete minimal user experience.

### User Story 4.1 — Complete First-Run Setup

**As a new user, I want guided setup so that I can configure MicMute correctly.**

#### Acceptance Criteria

The onboarding flow explains:

* System-level mute behavior.
* Why meeting apps may display a separate mute state.
* Which device MicMute controls.
* Why shortcut-monitoring permission may be needed.
* That no audio is recorded.
* That the app works offline.

The onboarding flow must:

* Show the current device.
* Show device compatibility.
* Allow shortcut configuration.
* Allow a mute and unmute test.
* Be reopenable from Settings.
* Avoid requesting unnecessary permissions.

### User Story 4.2 — Launch at Login

**As a user, I want MicMute to start after I sign in so that microphone controls are always available.**

#### Acceptance Criteria

* Launch at Login can be enabled or disabled.
* The UI reflects actual registration state.
* Disabling the setting unregisters the app.
* No privileged helper is installed.
* Startup preserves the current microphone state.
* Login-item failure produces a clear warning.

### User Story 4.3 — Configure Feedback

**As a user, I want control over overlays and sounds so that feedback matches my preferences.**

#### Acceptance Criteria

* Overlay feedback can be enabled or disabled.
* Sound feedback can be enabled or disabled.
* Sounds are disabled by default.
* Error information remains accessible.
* Settings apply immediately.
* Reduce Motion is respected.

### User Story 4.4 — Review Privacy Information

**As a privacy-conscious user, I want to understand what the app accesses and stores.**

#### Acceptance Criteria

* Settings state that no microphone audio is captured.
* Settings state that no analytics are collected.
* Settings state that unrelated keyboard input is not stored.
* Current permission status is visible.
* Diagnostic export is manual.
* The privacy explanation is available offline.

### Phase Completion Criteria

* First-run onboarding is complete.
* Settings are keyboard accessible.
* Launch at Login works after logout and login.
* VoiceOver labels are available.
* No unnecessary permission is requested.
* Settings persist across upgrades.

---

## Phase 5 — Reliability and Hardware Hardening

### Objective

Make system-level microphone control reliable across long sessions and hardware changes.

### User Story 5.1 — Recover After Sleep and Wake

**As a user, I want MicMute to keep working after my Mac sleeps.**

#### Acceptance Criteria

* Device listeners resume after wake.
* Global shortcuts resume after wake.
* The controlled device is re-resolved.
* The physical device state is reread.
* MicMute does not apply stale cached state.
* Event monitoring is recreated when necessary.

### User Story 5.2 — Recover from Device Failures

**As a user, I want MicMute to fail safely when a microphone disconnects or becomes unavailable.**

#### Acceptance Criteria

* Device loss does not crash the app.
* Pending audio operations are cancelled safely.
* The state changes to disconnected or unavailable.
* Stored restoration values remain associated with the correct device.
* Reconnection does not restore values to the wrong device.
* The app does not claim success during failure.

### User Story 5.3 — Preserve Volume Reliably

**As a user, I want my original microphone volume restored correctly after fallback muting.**

#### Acceptance Criteria

* Original values are captured only when entering mute.
* Repeated mute operations do not replace stored values with zero.
* Unmute restores master or per-channel values accurately.
* Restoration failures are visible.
* Channel layout changes invalidate unsafe cached values.
* Interrupted hold sessions are recoverable.

### User Story 5.4 — Operate for Long Sessions

**As a user, I want the app to remain stable throughout the workday.**

#### Acceptance Criteria

* A 24-hour stability test completes without a crash.
* No unbounded memory growth occurs.
* Idle CPU remains within the target.
* Repeated mute and unmute actions do not degrade performance.
* At least 10,000 simulated state transitions pass.
* Repeated Bluetooth reconnects do not leak resources.

### Phase Completion Criteria

* Sleep and wake tests pass.
* Screen lock and unlock tests pass.
* Bluetooth reconnect tests pass.
* USB disconnect tests pass.
* Virtual-device tests pass.
* Long-session performance targets are met.
* No critical restoration defect remains open.

---

## Phase 6 — Open-Source and Public Release

### Objective

Prepare the app for public use and source-code release.

### User Story 6.1 — Install a Trusted Release

**As a user, I want to install MicMute without disabling macOS security.**

#### Acceptance Criteria

* Release builds are code signed.
* Direct-download builds are notarized.
* Installation does not require disabling Gatekeeper.
* Installation does not require disabling System Integrity Protection.
* Checksums are published.
* Supported macOS and hardware versions are documented.

### User Story 6.2 — Audit Privacy Behavior

**As an open-source user, I want to verify that MicMute does not record or transmit my data.**

#### Acceptance Criteria

* The source code is publicly available.
* No analytics SDK is included.
* No audio-recording API is used.
* No automatic network client is required.
* Keyboard processing is limited to configured shortcuts.
* Diagnostic fields are documented.
* Release builds function with outbound network access blocked.

### User Story 6.3 — Contribute to the Project

**As a developer, I want clear documentation so that I can build and improve the project.**

#### Acceptance Criteria

The repository includes:

* README.
* Product overview.
* Architecture documentation.
* Build instructions.
* Permission explanation.
* Device compatibility matrix.
* Contribution guidelines.
* Code of conduct.
* Issue templates.
* Security-reporting process.
* Open-source license.

### User Story 6.4 — Understand Known Limitations

**As a user, I want device limitations documented so that I know what behavior to expect.**

#### Acceptance Criteria

Documentation explains:

* Native mute versus legacy gain/stream recovery.
* Unsupported-device behavior.
* Meeting-app mute indicators.
* Default-device versus pinned-device behavior.
* Virtual-device limitations.
* Known hardware-specific issues.

### Phase Completion Criteria

* A signed and notarized Apple Silicon build is published.
* Source code is public.
* Privacy behavior is documented.
* Compatibility matrix is published.
* No critical or high-severity defects remain open.
* Mac App Store feasibility is evaluated separately.

---

# 16. Testing Strategy

## 16.1 Unit Tests

Cover:

* Toggle state transitions.
* Hold state transitions.
* Hold restoration.
* Auto-repeat suppression.
* Lost key-up recovery.
* Native mute verification.
* Explicit-provider input-stream deactivation, stability verification, and
  exact restoration.
* Legacy volume restoration without a mute claim.
* Device UID mapping.
* Shortcut validation.
* Permission-state mapping.
* Error-state transitions.

## 16.2 Integration Tests

Cover:

* Core Audio property reads and writes.
* Default-device listeners.
* Device-property listeners.
* Device connection and disconnection.
* Sleep and wake.
* Screen lock and unlock.
* Shortcut event monitoring.
* Launch at Login registration.
* Settings persistence.

## 16.3 Manual Hardware Matrix

Test with:

* Built-in MacBook microphone.
* AirPods.
* Bluetooth headset from another vendor.
* USB microphone.
* USB audio interface.
* BlackHole.
* Loopback.
* Aggregate input device.
* Multi-channel interface.
* External keyboard.
* Multiple displays.
* Clamshell mode.

## 16.4 Failure Testing

Test:

* Device disconnects during mute.
* Device disconnects during unmute.
* Device changes during hold-to-mute.
* Permission revoked while app is running.
* Event listener disabled.
* Audio property write succeeds but verification fails.
* App terminates during legacy stream or gain recovery.
* App restarts with stale metadata.
* Pinned device reconnects with a changed channel layout.

---

# 17. Release Priorities

## P0 — Required for Initial MVP

* System-level microphone mute.
* Toggle shortcut.
* Hold-to-mute shortcut.
* Manual menu-bar control.
* Enumeration and verified control of all connected input devices.
* Explicit partial-failure reporting when any connected input is unsupported.
* Follow System Default mode.
* Menu bar state.
* On-screen overlay.
* Shortcut configuration.
* Permission handling.
* Startup state preservation.
* Fully offline operation.

## P1 — Required Before Stable Public Release

* Pinned microphone mode.
* Bluetooth device support.
* USB device support.
* Virtual-device testing.
* Legacy stream and gain recovery.
* Multi-channel restoration.
* Multi-display overlay.
* Launch at Login.
* Privacy-safe diagnostics.
* VoiceOver review.
* Signed and notarized distribution.
* Open-source documentation.

## P2 — Future Enhancements

* Intel Mac support.
* Additional languages.
* Per-device shortcut profiles.
* Optional overlay positioning.
* Custom feedback sounds.
* Mac App Store edition.
* Additional advanced Core Audio diagnostics.

---

# 18. Key Risks and Mitigations

## Risk 1 — A Meeting Application Uses a Different Microphone

A meeting application may be configured to use a device different from the macOS default input.

### Mitigation

* Use All System Inputs as the default and recommended mode.
* Show the controlled input scope prominently.
* Support pinned-device mode.
* Report unsupported inputs as a partial failure rather than claiming system-wide silence.

---

## Risk 2 — Some Devices Do Not Support Native Mute

### Mitigation

* Detect device capabilities dynamically.
* Prefer a writable input-scope native mute and verify immediate and stable
  read-back.
* Use stream deactivation only for an explicitly verified provider or for
  restoring legacy metadata; it is not a fallback privacy guarantee.
* Report unsupported devices honestly.

---

## Risk 3 — Restoration Leaves Streams Disabled

### Mitigation

* Store active bits per device UID and exact stream topology.
* Never overwrite stored originals during repeated mute calls.
* Serialize audio operations.
* Recover interrupted hold sessions.
* Re-enumerate and validate topology before applying restoration.
* Preserve restore-only support for legacy volume snapshots.

---

## Risk 4 — Shortcut Monitoring Is Unavailable

### Mitigation

* Provide manual menu-bar controls.
* Keep the registered toggle shortcut available.
* Display permission status clearly.
* Guide the user to System Settings.
* Recheck permission after the user returns.
* Avoid requesting unrelated permissions.

---

## Risk 5 — Device Switching Produces Inconsistent State

### Mitigation

* Use one authoritative state machine.
* Identify devices by persistent UID.
* Serialize device transitions.
* Verify every state change.
* Avoid restoring cached values to an unknown device.

---

## Risk 6 — Meeting App Displays “Unmuted”

### Mitigation

* Explain that MicMute controls the system audio device.
* Show verified system state in the menu bar and overlay.
* Do not claim to synchronize application UI.
* Document this behavior as expected rather than as an error.

---

# 19. Final Product Definition

MicMute is considered complete when a user can:

1. Install and launch the app.
2. Grant Input Monitoring only when hold-to-mute is needed.
3. Configure toggle and hold-to-mute shortcuts.
4. Mute or unmute every controllable connected microphone from any application.
5. Temporarily mute while holding a shortcut.
6. Control the microphone manually from the menu bar.
7. See the verified microphone state continuously.
8. Receive immediate visual feedback.
9. Use All System Inputs so applications cannot bypass mute by selecting another controllable device.
10. Follow the macOS default input device or pin a specific microphone when desired.
11. Switch between built-in, Bluetooth, USB, and supported virtual devices.
12. Start the app automatically at login.
13. Use all core functionality without internet access.
14. Understand when a device cannot be controlled.
15. Audit the open-source code and confirm that no audio or personal data is collected.

The core reliability guarantee is:

> When MicMute reports that the system input is muted, it has successfully changed and verified the controllable audio state of every connected macOS input device. Unsupported or failed inputs are reported instead of being presented as safely muted.

The product does not synchronize meeting-application mute buttons. Its responsibility ends at the macOS audio-device layer.
