import AppKit
import MicMuteCore
import SwiftUI

@MainActor
final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
  var onClose: (() -> Void)?

  init(model: AppModel, settings: SettingsStore) {
    let root = OnboardingView(model: model, settings: settings)
      .frame(width: 700, height: 540)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 700, height: 540),
      styleMask: [.titled, .closable, .miniaturizable],
      backing: .buffered,
      defer: false
    )
    window.title = "Welcome to MicMute"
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

struct OnboardingView: View {
  @ObservedObject var model: AppModel
  @ObservedObject var settings: SettingsStore
  @State private var step = 0

  private let stepTitles = [
    "How MicMute works", "Your microphone", "Shortcuts", "Privacy", "Ready",
  ]

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 7) {
        ForEach(stepTitles.indices, id: \.self) { index in
          Capsule()
            .fill(index <= step ? Color.accentColor : Color.secondary.opacity(0.2))
            .frame(height: 4)
            .accessibilityLabel("Step \(index + 1): \(stepTitles[index])")
        }
      }
      .padding(.horizontal, 30)
      .padding(.top, 24)

      Group {
        switch step {
        case 0: behaviorStep
        case 1: deviceStep
        case 2: shortcutsStep
        case 3: privacyStep
        default: readyStep
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .padding(34)

      Divider()
      HStack {
        Button("Back") { step -= 1 }
          .disabled(step == 0)
        Spacer()
        Text("\(step + 1) of \(stepTitles.count)")
          .font(.caption)
          .foregroundStyle(.secondary)
        Spacer()
        if step < stepTitles.count - 1 {
          Button("Continue") { step += 1 }
            .buttonStyle(.borderedProminent)
        } else {
          Button("Finish Setup") { model.completeOnboarding() }
            .buttonStyle(.borderedProminent)
        }
      }
      .padding(20)
    }
  }

  private var behaviorStep: some View {
    VStack(spacing: 22) {
      VerificationRing(state: model.status.state, size: 104)
      Text("One mute control, across every app")
        .font(.system(size: 30, weight: .bold, design: .rounded))
      Text(
        "MicMute controls your microphone at the macOS audio-device level. Zoom, Google Meet, Discord, and other apps may still display their own mute status, but they receive no audio after MicMute has successfully muted and verified the selected device."
      )
      .font(.title3)
      .multilineTextAlignment(.center)
      .foregroundStyle(.secondary)
      .frame(maxWidth: 570)
      Label("MicMute never presses buttons in other applications.", systemImage: "checkmark.shield")
        .foregroundStyle(.secondary)
    }
  }

  private var deviceStep: some View {
    VStack(spacing: 22) {
      Text("Your controlled microphone")
        .font(.system(size: 28, weight: .bold, design: .rounded))
      StatusCardForOnboarding(model: model)
      Picker(
        "Device control",
        selection: Binding(
          get: {
            switch settings.preferences.controlMode {
            case .allInputDevices: "__all_inputs__"
            case .followSystemDefault: "__system_default__"
            case .pinned(let uid): uid
            }
          },
          set: {
            switch $0 {
            case "__all_inputs__": model.setControlMode(.allInputDevices)
            case "__system_default__": model.setControlMode(.followSystemDefault)
            default: model.setControlMode(.pinned(uid: $0))
            }
          }
        )
      ) {
        Text("All System Inputs (Recommended)").tag("__all_inputs__")
        Text("Follow System Default").tag("__system_default__")
        ForEach(model.devices) { Text($0.name).tag($0.uid) }
      }
      .frame(maxWidth: 440)
      Text(
        "All System Inputs mutes every controllable microphone so apps cannot bypass MicMute by selecting a different input. Unsupported inputs are reported instead of being shown as safely muted."
      )
      .multilineTextAlignment(.center)
      .foregroundStyle(.secondary)
      .frame(maxWidth: 520)
    }
  }

  private var shortcutsStep: some View {
    VStack(spacing: 24) {
      Text("Choose two separate shortcuts")
        .font(.system(size: 28, weight: .bold, design: .rounded))
      shortcutLine("Toggle mute", shortcut: settings.preferences.toggleShortcut) {
        settings.preferences.toggleShortcut = $0
      }
      shortcutLine("Hold to mute", shortcut: settings.preferences.holdShortcut) {
        settings.preferences.holdShortcut = $0
      }
      Text(
        "Click a field, then combine Command, Option, Control, or Shift with a letter, number, punctuation, arrow, navigation, keypad, or F1–F20 key. Toggle works globally without permission; hold-to-mute needs Input Monitoring."
      )
      .multilineTextAlignment(.center)
      .foregroundStyle(.secondary)
      .frame(maxWidth: 540)
    }
  }

  private var privacyStep: some View {
    VStack(spacing: 20) {
      Image(systemName: "hand.raised.fill")
        .font(.system(size: 62))
        .foregroundStyle(Color.accentColor)
      Text("Private by design")
        .font(.system(size: 28, weight: .bold, design: .rounded))
      VStack(alignment: .leading, spacing: 13) {
        Label("No microphone audio is captured", systemImage: "checkmark.circle.fill")
        Label("No network requests or analytics", systemImage: "checkmark.circle.fill")
        Label("No unrelated keyboard input is stored", systemImage: "checkmark.circle.fill")
        Label("No Accessibility permission", systemImage: "checkmark.circle.fill")
      }
      .font(.title3)
      .foregroundStyle(.secondary)
      HStack {
        Button("Enable Hold-to-Mute") { model.requestShortcutPermission() }
        Button("Open System Settings") { model.permission.openSystemSettings() }
      }
      Text(
        model.permission.inputMonitoringGranted
          ? "Permission granted" : "Permission not granted — you can continue and use the menu bar"
      )
      .font(.caption)
      .foregroundStyle(model.permission.inputMonitoringGranted ? .green : .orange)
    }
  }

  private var readyStep: some View {
    VStack(spacing: 22) {
      VerificationRing(state: model.status.state, size: 104)
      Text("MicMute is ready")
        .font(.system(size: 30, weight: .bold, design: .rounded))
      Text(
        "Test the current microphone now. MicMute shows success only after Core Audio confirms the new state."
      )
      .multilineTextAlignment(.center)
      .foregroundStyle(.secondary)
      .frame(maxWidth: 520)
      Button(model.actionTitle) { model.toggleMicrophone() }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!model.status.canToggle || model.isBusy)
      Text("Current device: \(model.controlledDeviceName) • \(model.status.mechanism.displayName)")
        .font(.caption)
        .foregroundStyle(.secondary)
    }
  }

  private func shortcutLine(
    _ label: String,
    shortcut: MicMuteCore.KeyboardShortcut,
    onCapture: @escaping (MicMuteCore.KeyboardShortcut) -> Void
  ) -> some View {
    HStack {
      Text(label).font(.headline)
      Spacer()
      ShortcutRecorderView(shortcut: shortcut, accessibilityLabel: label) { candidate in
        let other =
          label == "Toggle mute"
          ? settings.preferences.holdShortcut : settings.preferences.toggleShortcut
        if ShortcutValidator.validate(candidate, other: other).canSave { onCapture(candidate) }
      }
      .frame(width: 154, height: 30)
    }
    .frame(maxWidth: 430)
  }
}

private struct StatusCardForOnboarding: View {
  @ObservedObject var model: AppModel

  var body: some View {
    HStack(spacing: 15) {
      VerificationRing(state: model.status.state, size: 60)
      VStack(alignment: .leading, spacing: 4) {
        Text(model.controlledDeviceName).font(.headline)
        Text(model.status.mechanism.displayName).foregroundStyle(.secondary)
        Text(model.status.state.title).font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
    }
    .padding(16)
    .frame(maxWidth: 500)
    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 15))
  }
}
