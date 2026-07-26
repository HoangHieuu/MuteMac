import MicMuteCore
import SwiftUI

/// The menu is status, action, settings, quit. Everything explanatory — the
/// selected mechanism, both shortcut combinations, the Input Monitoring
/// rationale, setup, and device refresh — already lives in the Settings
/// window, so repeating it here only buried the one control the user opened
/// the menu to reach. Warnings still appear, because a privacy utility may
/// never quietly hide an incomplete or failed result.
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
        if let detail = model.status.detail {
          Text(detail)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(2)
        }
      }
      .accessibilityElement(children: .combine)

      Divider()

      Button(model.actionTitle) {
        model.toggleMicrophone()
      }
      .disabled(!model.status.canToggle || model.isBusy || model.holdIsActive)

      // An input muted outside the current scope is silent for every
      // application while the status above reports the in-scope device as
      // active. That contradiction has to be visible, and clearing it is an
      // explicit choice rather than something the mode change did quietly.
      if !model.outOfScopeMutedNames.isEmpty {
        Text(
          "Still muted, outside current scope: "
            + model.outOfScopeMutedNames.joined(separator: ", ")
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        Button("Unmute Those Inputs") {
          model.clearOutOfScopeMutes()
        }
        .disabled(model.isBusy || model.holdIsActive)
      }

      if !model.isToggleShortcutRegistered, model.toggleShortcutFailure != nil {
        Text("Toggle shortcut unavailable — choose another in Settings.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      if !permission.inputMonitoringGranted {
        Button("Enable Hold-to-Mute…") {
          model.permission.openSystemSettings()
        }
      }

      Divider()

      Button("Settings…") {
        model.presentSettings()
      }
      Button("Quit MicMute") {
        NSApplication.shared.terminate(nil)
      }
      .keyboardShortcut("q")
    }
  }
}
