import AppKit
import Combine
import MicMuteCore

@MainActor
final class PermissionManager: ObservableObject {
  @Published private(set) var inputMonitoringGranted = false

  private let monitor: GlobalShortcutMonitor

  init(monitor: GlobalShortcutMonitor) {
    self.monitor = monitor
    refresh()
  }

  func refresh() {
    inputMonitoringGranted = monitor.hasPermission
  }

  func request() {
    _ = monitor.requestPermission()
    refresh()
  }

  func openSystemSettings() {
    guard
      let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
    else { return }
    NSWorkspace.shared.open(url)
  }
}
