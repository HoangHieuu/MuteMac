import Combine
import Foundation
import ServiceManagement

@MainActor
final class LaunchAtLoginManager: ObservableObject {
  enum RegistrationState: Equatable {
    case disabled
    case enabled
    case requiresApproval
    case failed(String)
  }

  @Published private(set) var state: RegistrationState = .disabled

  init() { refresh() }

  var isEnabled: Bool { state == .enabled || state == .requiresApproval }

  func refresh() {
    switch SMAppService.mainApp.status {
    case .enabled: state = .enabled
    case .requiresApproval: state = .requiresApproval
    case .notRegistered, .notFound: state = .disabled
    @unknown default: state = .disabled
    }
  }

  func setEnabled(_ enabled: Bool) {
    do {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
      refresh()
    } catch {
      state = .failed(error.localizedDescription)
    }
  }
}
