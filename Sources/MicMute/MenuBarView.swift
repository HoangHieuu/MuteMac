import MicMuteCore
import SwiftUI

struct MenuBarView: View {
  @ObservedObject var model: AppModel
  @ObservedObject var permission: PermissionManager

  var body: some View {
    Group {
      VStack(alignment: .leading, spacing: 2) {
        Label(model.status.state.title, systemImage: model.status.state.systemImage)
          .font(.headline)
        Text(model.controlledDeviceName)
          .font(.caption)
          .foregroundStyle(.secondary)
        Text(model.status.mechanism.displayName)
          .font(.caption2)
          .foregroundStyle(.secondary)
        if let detail = model.status.detail {
          Text(detail)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(5)
        }
      }
      .accessibilityElement(children: .combine)

      Divider()

      Button(model.actionTitle) {
        model.toggleMicrophone()
      }
      .disabled(!model.status.canToggle || model.isBusy || model.holdIsActive)

      if model.isToggleShortcutRegistered {
        Label(
          "Toggle shortcut active: \(model.settings.preferences.toggleShortcut.displayName)",
          systemImage: "keyboard.fill"
        )
      } else if let failure = model.toggleShortcutFailure {
        Label("Toggle shortcut unavailable", systemImage: "exclamationmark.triangle.fill")
        Text(failure.localizedDescription)
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      if !permission.inputMonitoringGranted {
        Label("Hold-to-mute unavailable", systemImage: "keyboard.badge.ellipsis")
        Text(
          "The toggle shortcut works without Input Monitoring. Grant this permission only to use the hold shortcut."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        Button("Enable Hold Shortcut…") {
          model.permission.openSystemSettings()
        }
      }

      Divider()

      Text("Hold to mute: \(model.settings.preferences.holdShortcut.displayName)")

      Divider()

      Button("Open Settings…") {
        model.presentSettings()
      }
      Button("Run Setup Again…") {
        model.presentOnboarding()
      }
      Button("Refresh Microphones") {
        Task { await model.refresh(preserveLogicalMuteOnDeviceChange: false) }
      }

      Divider()

      Button("Quit MicMute") {
        NSApplication.shared.terminate(nil)
      }
      .keyboardShortcut("q")
    }
  }
}
