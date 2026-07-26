import Foundation

public struct AppPreferences: Codable, Equatable, Sendable {
  public var launchAtLogin: Bool
  public var showOverlay: Bool
  public var playFeedbackSounds: Bool
  public var showDetailedErrorOverlays: Bool
  public var hasCompletedOnboarding: Bool
  public var toggleShortcut: KeyboardShortcut
  public var holdShortcut: KeyboardShortcut
  public var controlMode: DeviceControlMode

  public init(
    launchAtLogin: Bool = false,
    showOverlay: Bool = true,
    playFeedbackSounds: Bool = false,
    showDetailedErrorOverlays: Bool = true,
    hasCompletedOnboarding: Bool = false,
    toggleShortcut: KeyboardShortcut = .defaultToggle,
    holdShortcut: KeyboardShortcut = .defaultHold,
    controlMode: DeviceControlMode = .allInputDevices
  ) {
    self.launchAtLogin = launchAtLogin
    self.showOverlay = showOverlay
    self.playFeedbackSounds = playFeedbackSounds
    self.showDetailedErrorOverlays = showDetailedErrorOverlays
    self.hasCompletedOnboarding = hasCompletedOnboarding
    self.toggleShortcut = toggleShortcut
    self.holdShortcut = holdShortcut
    self.controlMode = controlMode
  }

  public static let defaults = AppPreferences()

  private enum CodingKeys: String, CodingKey {
    case launchAtLogin
    case showOverlay
    case playFeedbackSounds
    case showDetailedErrorOverlays
    case hasCompletedOnboarding
    case toggleShortcut
    case holdShortcut
    case controlMode
  }

  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    launchAtLogin = try values.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
    showOverlay = try values.decodeIfPresent(Bool.self, forKey: .showOverlay) ?? true
    playFeedbackSounds =
      try values.decodeIfPresent(Bool.self, forKey: .playFeedbackSounds) ?? false
    showDetailedErrorOverlays =
      try values.decodeIfPresent(Bool.self, forKey: .showDetailedErrorOverlays) ?? true
    hasCompletedOnboarding =
      try values.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
    toggleShortcut =
      try values.decodeIfPresent(KeyboardShortcut.self, forKey: .toggleShortcut) ?? .defaultToggle
    holdShortcut =
      try values.decodeIfPresent(KeyboardShortcut.self, forKey: .holdShortcut) ?? .defaultHold
    controlMode =
      try values.decodeIfPresent(DeviceControlMode.self, forKey: .controlMode)
      ?? .allInputDevices
  }

  public func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(launchAtLogin, forKey: .launchAtLogin)
    try values.encode(showOverlay, forKey: .showOverlay)
    try values.encode(playFeedbackSounds, forKey: .playFeedbackSounds)
    try values.encode(showDetailedErrorOverlays, forKey: .showDetailedErrorOverlays)
    try values.encode(hasCompletedOnboarding, forKey: .hasCompletedOnboarding)
    try values.encode(toggleShortcut, forKey: .toggleShortcut)
    try values.encode(holdShortcut, forKey: .holdShortcut)
    try values.encode(controlMode, forKey: .controlMode)
  }
}
