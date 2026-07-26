import AppKit
import MicMuteCore
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
  var onClose: (() -> Void)?

  init(model: AppModel) {
    let root = SettingsRootView(model: model)
      .frame(width: 680, height: 520)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 680, height: 520),
      styleMask: [.titled, .closable, .miniaturizable],
      backing: .buffered,
      defer: false
    )
    window.title = "MicMute Settings"
    window.contentViewController = NSHostingController(rootView: root)
    window.isReleasedWhenClosed = false
    super.init(window: window)
    window.delegate = self
  }

  required init?(coder: NSCoder) { nil }

  func windowWillClose(_ notification: Notification) {
    onClose?()
  }
}

struct SettingsRootView: View {
  @ObservedObject var model: AppModel

  var body: some View {
    TabView {
      GeneralSettingsView(model: model)
        .tabItem { Label("General", systemImage: "gearshape") }
      ShortcutSettingsView(model: model)
        .tabItem { Label("Shortcuts", systemImage: "keyboard") }
      AudioSettingsView(model: model)
        .tabItem { Label("Audio", systemImage: "waveform") }
      PrivacySettingsView(model: model)
        .tabItem { Label("Privacy", systemImage: "hand.raised") }
    }
  }
}

private struct StatusCard: View {
  @ObservedObject var model: AppModel

  var body: some View {
    HStack(spacing: 18) {
      VerificationRing(state: model.status.state, size: 68)
      VStack(alignment: .leading, spacing: 5) {
        Text(model.status.state.title)
          .font(.title2.weight(.semibold))
        Text(model.controlledDeviceName)
          .foregroundStyle(.secondary)
        Text(model.status.mechanism.displayName)
          .font(.caption)
          .foregroundStyle(.secondary)
        if let detail = model.status.detail, model.status.state != .unknown {
          Text(detail)
            .font(.caption)
            .foregroundStyle(model.status.state == .operationFailed ? .red : .secondary)
            .lineLimit(2)
        }
        if model.status.state == .operationFailed,
          let lastVerifiedState = model.status.lastVerifiedState
        {
          Text("Last verified: \(lastVerifiedState.title). This may no longer be current.")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      Spacer()
      Button(model.actionTitle) { model.toggleMicrophone() }
        .buttonStyle(.borderedProminent)
        .disabled(!model.status.canToggle || model.isBusy || model.holdIsActive)
    }
    .padding(18)
    .background(
      .quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous)
    )
    .accessibilityElement(children: .contain)
  }
}

private struct GeneralSettingsView: View {
  @ObservedObject var model: AppModel

  var body: some View {
    Form {
      StatusCard(model: model)

      Section("Startup") {
        Toggle(
          "Launch MicMute at login",
          isOn: Binding(
            get: { model.launchAtLogin.isEnabled },
            set: { model.setLaunchAtLogin($0) }
          ))
        if model.launchAtLogin.state == .requiresApproval {
          Text("macOS requires approval in System Settings > General > Login Items.")
            .font(.caption)
            .foregroundStyle(.orange)
        }
        if case .failed(let message) = model.launchAtLogin.state {
          Text(message).font(.caption).foregroundStyle(.red)
        }
      }

      Section("Feedback") {
        Toggle("Show on-screen confirmation", isOn: preferenceBinding(\.showOverlay))
        Toggle("Play feedback sounds", isOn: preferenceBinding(\.playFeedbackSounds))
        Toggle("Show detailed error overlays", isOn: preferenceBinding(\.showDetailedErrorOverlays))
        Text("Sounds are off by default. Errors remain visible even when other feedback is off.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      Section {
        Button("Run setup again…") { model.presentOnboarding() }
      }
    }
    .formStyle(.grouped)
  }

  private func preferenceBinding(_ keyPath: WritableKeyPath<AppPreferences, Bool>) -> Binding<Bool>
  {
    Binding(
      get: { model.settings.preferences[keyPath: keyPath] },
      set: { model.settings.preferences[keyPath: keyPath] = $0 }
    )
  }
}

struct ShortcutSettingsView: View {
  @ObservedObject var model: AppModel
  @State private var toggleMessage: String?
  @State private var holdMessage: String?

  var body: some View {
    Form {
      Section {
        Text(
          "Use Command, Option, Control, or Shift with letters, numbers, punctuation, arrows, navigation keys, keypad keys, or F1–F20. Toggle registers directly with macOS and needs no permission; hold-to-mute needs Input Monitoring for key release."
        )
        .foregroundStyle(.secondary)
      }

      Section("Toggle mute") {
        shortcutRow(
          shortcut: model.settings.preferences.toggleShortcut,
          label: "Toggle shortcut",
          message: currentMessage(
            transient: toggleMessage,
            shortcut: model.settings.preferences.toggleShortcut,
            other: model.settings.preferences.holdShortcut
          ),
          testAction: model.testToggleShortcut
        ) { candidate in
          apply(candidate, kind: .toggle)
        }
        Label(
          model.isToggleShortcutRegistered
            ? "Registered globally with macOS"
            : "Not currently registered",
          systemImage: model.isToggleShortcutRegistered
            ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
        )
        .font(.caption)
        .foregroundStyle(model.isToggleShortcutRegistered ? .green : .orange)
      }

      Section("Hold to mute") {
        shortcutRow(
          shortcut: model.settings.preferences.holdShortcut,
          label: "Hold-to-mute shortcut",
          message: currentMessage(
            transient: holdMessage,
            shortcut: model.settings.preferences.holdShortcut,
            other: model.settings.preferences.toggleShortcut
          ),
          testAction: model.testHoldShortcut
        ) { candidate in
          apply(candidate, kind: .hold)
        }
      }

      Section {
        HStack {
          Button("Reset to Defaults") {
            model.settings.resetShortcuts()
            toggleMessage = nil
            holdMessage = nil
          }
          Spacer()
          Text("Click a field, press the combination, or press Esc to cancel.")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
    }
    .formStyle(.grouped)
  }

  private enum Kind { case toggle, hold }

  @ViewBuilder
  private func shortcutRow(
    shortcut: MicMuteCore.KeyboardShortcut,
    label: String,
    message: String?,
    testAction: @escaping () -> Void,
    capture: @escaping (MicMuteCore.KeyboardShortcut) -> Void
  ) -> some View {
    HStack {
      Text(label)
      Spacer()
      ShortcutRecorderView(shortcut: shortcut, accessibilityLabel: label, onCapture: capture)
        .frame(width: 154, height: 30)
      Button("Test", action: testAction)
    }
    if let message {
      Label(message, systemImage: "exclamationmark.triangle")
        .font(.caption)
        .foregroundStyle(.orange)
    }
  }

  private func apply(_ candidate: MicMuteCore.KeyboardShortcut, kind: Kind) {
    let other =
      kind == .toggle
      ? model.settings.preferences.holdShortcut
      : model.settings.preferences.toggleShortcut
    let validation = ShortcutValidator.validate(candidate, other: other)
    let message: String?
    switch validation {
    case .valid:
      message = nil
    case .warning(let text), .invalid(let text):
      message = text
    }
    if validation.canSave {
      if kind == .toggle {
        model.settings.preferences.toggleShortcut = candidate
      } else {
        model.settings.preferences.holdShortcut = candidate
      }
    }
    if kind == .toggle { toggleMessage = message } else { holdMessage = message }
  }

  private func currentMessage(
    transient: String?,
    shortcut: MicMuteCore.KeyboardShortcut,
    other: MicMuteCore.KeyboardShortcut
  ) -> String? {
    if let transient { return transient }
    if case .warning(let message) = ShortcutValidator.validate(shortcut, other: other) {
      return message
    }
    return nil
  }
}

private struct AudioSettingsView: View {
  @ObservedObject var model: AppModel

  private var selection: Binding<String> {
    Binding {
      switch model.settings.preferences.controlMode {
      case .allInputDevices: "__all_inputs__"
      case .followSystemDefault: "__system_default__"
      case .pinned(let uid): uid
      }
    } set: { value in
      switch value {
      case "__all_inputs__": model.setControlMode(.allInputDevices)
      case "__system_default__": model.setControlMode(.followSystemDefault)
      default: model.setControlMode(.pinned(uid: value))
      }
    }
  }

  var body: some View {
    Form {
      StatusCard(model: model)

      Section("Controlled microphone") {
        Picker("Device control", selection: selection) {
          Text("All System Inputs (Recommended)").tag("__all_inputs__")
          Text("Follow System Default").tag("__system_default__")
          Divider()
          ForEach(model.devices) { device in
            Text(device.name).tag(device.uid)
          }
        }
        .disabled(
          model.isBusy || model.status.pendingRestoration || model.status.state.isVerifiedMuted)
        Text(controlModeExplanation)
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      Section("Device capability") {
        if model.settings.preferences.controlMode == .allInputDevices {
          LabeledContent("Scope", value: "\(model.devices.count) connected input(s)")
          ForEach(model.devices) { device in
            LabeledContent(
              device.name,
              value: DeviceMutingPolicy.preferredMechanism(for: device).displayName
            )
          }
          Text(
            "MicMute applies verified device-level mute to every controllable input. Inputs without a writable native mute control are reported as unsupported unless their provider supplies an independently verified cross-process stream path."
          )
          .font(.caption)
          .foregroundStyle(.secondary)
        } else if let device = model.status.device {
          LabeledContent("Persistent UID", value: device.uid)
          LabeledContent("Transport", value: device.transport)
          LabeledContent("Input channels", value: "\(device.inputChannelCount)")
          LabeledContent(
            "Input streams",
            value:
              "\(device.inputStreams.count) total, \(device.inputStreams.filter(\.isActiveWritable).count) writable"
          )
          LabeledContent(
            "Native mute",
            value: capability(
              device.capabilities.hasNativeMute, writable: device.capabilities.nativeMuteWritable))
          LabeledContent(
            "Master input volume",
            value: capability(
              device.capabilities.hasMasterVolume,
              writable: device.capabilities.masterVolumeWritable))
          LabeledContent(
            "Writable volume channels",
            value: device.capabilities.writableVolumeChannels.map(String.init).joined(
              separator: ", "
            ).nilIfEmpty ?? "None")
          LabeledContent("Selected mechanism", value: model.status.mechanism.displayName)
          if model.status.mechanism == .masterVolumeFallback
            || model.status.mechanism == .perChannelVolumeFallback
          {
            Text(
              "This is legacy recovery state. Minimum input gain is attenuation, not verified silence; restore it, then mute again using native device mute when available."
            )
            .font(.caption)
            .foregroundStyle(.orange)
          }
        } else {
          Text("Reconnect the pinned microphone or choose Follow System Default.")
            .foregroundStyle(.secondary)
        }
      }

      Section {
        Button("Refresh Device List") {
          Task { await model.refresh(preserveLogicalMuteOnDeviceChange: false) }
        }
      }
    }
    .formStyle(.grouped)
  }

  private func capability(_ exists: Bool, writable: Bool) -> String {
    if !exists { return "Unavailable" }
    return writable ? "Writable" : "Read-only"
  }

  private var controlModeExplanation: String {
    switch model.settings.preferences.controlMode {
    case .allInputDevices:
      "MicMute mutes every controllable input at the device level and reports any connected input it cannot verify as silent."
    case .followSystemDefault:
      "MicMute follows the current macOS default input device."
    case .pinned:
      "The selected microphone stays pinned even when the system default changes."
    }
  }
}

private struct PrivacySettingsView: View {
  @ObservedObject var model: AppModel

  var body: some View {
    Form {
      Section {
        Label("No audio is recorded or analyzed", systemImage: "waveform.slash")
        Label("No analytics, accounts, or network requests", systemImage: "network.slash")
        Label("Unrelated keyboard input is not stored", systemImage: "keyboard.badge.ellipsis")
        Text(
          "MicMute controls the Core Audio device mute state. Meeting apps may still show their own separate mute status."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }

      Section("Hold-to-mute permission") {
        LabeledContent(
          "Input Monitoring",
          value: model.permission.inputMonitoringGranted ? "Granted" : "Not granted")
        Text(
          "This permission lets MicMute recognize the configured hold shortcut's press and release while another app is active. The toggle shortcut does not need it. Accessibility and microphone-recording permissions are not requested."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        if !model.permission.inputMonitoringGranted {
          Text(
            "The toggle shortcut remains available. Grant Input Monitoring only if you want hold-to-mute."
          )
          .font(.caption)
          .foregroundStyle(.orange)
        }
        HStack {
          Button("Request Permission") { model.requestShortcutPermission() }
          Button("Open System Settings") { model.permission.openSystemSettings() }
          Button("Recheck") { model.recheckShortcutPermission() }
        }
      }

      Section("Local diagnostics") {
        Text(
          "Exports only bounded technical events, timing, error codes, and hashed device identifiers. Export is always manual."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        Button("Export Diagnostics…") { model.exportDiagnostics() }
      }
    }
    .formStyle(.grouped)
  }
}

extension String {
  fileprivate var nilIfEmpty: String? { isEmpty ? nil : self }
}
