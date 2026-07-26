import Combine
import Foundation
import MicMuteCore

@MainActor
final class SettingsStore: ObservableObject {
  @Published var preferences: AppPreferences {
    didSet { persist() }
  }

  private let defaults: UserDefaults
  private let key = "appPreferences.v1"
  private let allInputsMigrationKey = "didAdoptAllInputControl.v1"

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    if let data = defaults.data(forKey: key),
      let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data)
    {
      if !defaults.bool(forKey: allInputsMigrationKey) {
        var loaded = decoded
        if loaded.controlMode == .followSystemDefault {
          loaded.controlMode = .allInputDevices
        }
        preferences = loaded
        defaults.set(true, forKey: allInputsMigrationKey)
        if let data = try? JSONEncoder().encode(loaded) {
          defaults.set(data, forKey: key)
        }
      } else {
        preferences = decoded
      }
    } else {
      preferences = .defaults
      defaults.set(true, forKey: allInputsMigrationKey)
    }
  }

  func resetShortcuts() {
    preferences.toggleShortcut = .defaultToggle
    preferences.holdShortcut = .defaultHold
  }

  private func persist() {
    guard let data = try? JSONEncoder().encode(preferences) else { return }
    defaults.set(data, forKey: key)
  }
}
