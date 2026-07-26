import Foundation

public struct HoldSession: Equatable, Sendable {
  public let deviceUID: String
  public let originalState: MicrophoneState
  public let startedAt: ContinuousClock.Instant
  public var muteWasApplied: Bool

  public init(
    deviceUID: String,
    originalState: MicrophoneState,
    startedAt: ContinuousClock.Instant = .now,
    muteWasApplied: Bool = false
  ) {
    self.deviceUID = deviceUID
    self.originalState = originalState
    self.startedAt = startedAt
    self.muteWasApplied = muteWasApplied
  }
}

public enum HoldBeginDecision: Equatable, Sendable {
  case mute
  case keepMuted
  case ignoreRepeatedKeyDown
  case unavailable
}

public enum HoldEndDecision: Equatable, Sendable {
  case restoreUnmuted(deviceUID: String)
  case keepMuted
  case noActiveSession
}

public enum HoldMuteCompletionDecision: Equatable, Sendable {
  case maintainHold
  case restoreImmediately(deviceUID: String)
  case ignore
}

public struct HoldStateMachine: Sendable {
  public private(set) var session: HoldSession?

  public init(session: HoldSession? = nil) {
    self.session = session
  }

  public mutating func begin(status: MicrophoneStatus) -> HoldBeginDecision {
    guard session == nil else { return .ignoreRepeatedKeyDown }
    guard let device = status.device else { return .unavailable }
    switch status.state {
    case .unmuted:
      session = HoldSession(deviceUID: device.uid, originalState: .unmuted)
      return .mute
    case .mutedNative, .mutedByStreamDeactivation:
      session = HoldSession(deviceUID: device.uid, originalState: status.state)
      return .keepMuted
    default:
      return .unavailable
    }
  }

  public mutating func markMuteApplied(_ applied: Bool) {
    if applied { session?.muteWasApplied = true }
  }

  public mutating func end() -> HoldEndDecision {
    guard let current = session else { return .noActiveSession }
    session = nil
    if current.originalState == .unmuted && current.muteWasApplied {
      return .restoreUnmuted(deviceUID: current.deviceUID)
    }
    return .keepMuted
  }

  public static func resolveMuteCompletion(
    holdIsStillActive: Bool,
    muteSucceeded: Bool,
    deviceUID: String
  ) -> HoldMuteCompletionDecision {
    guard muteSucceeded else { return .ignore }
    return holdIsStillActive ? .maintainHold : .restoreImmediately(deviceUID: deviceUID)
  }
}

public enum RoutedShortcutEvent: Equatable, Sendable {
  case toggle
  case holdDown
  case holdUp
}

public struct ShortcutEventRouter: Sendable {
  public var toggleShortcut: KeyboardShortcut
  public var holdShortcut: KeyboardShortcut
  private var pressedConfiguredKeys: Set<UInt16> = []

  public init(toggleShortcut: KeyboardShortcut, holdShortcut: KeyboardShortcut) {
    self.toggleShortcut = toggleShortcut
    self.holdShortcut = holdShortcut
  }

  public mutating func keyDown(
    keyCode: UInt16,
    modifiers: ShortcutModifiers,
    isAutoRepeat: Bool
  ) -> RoutedShortcutEvent? {
    guard !isAutoRepeat else { return nil }
    let shortcut = KeyboardShortcut(keyCode: keyCode, modifiers: modifiers)
    guard shortcut == toggleShortcut || shortcut == holdShortcut else { return nil }
    guard pressedConfiguredKeys.insert(keyCode).inserted else { return nil }
    return shortcut == toggleShortcut ? .toggle : .holdDown
  }

  public mutating func keyUp(keyCode: UInt16) -> RoutedShortcutEvent? {
    guard pressedConfiguredKeys.remove(keyCode) != nil else { return nil }
    return keyCode == holdShortcut.keyCode ? .holdUp : nil
  }

  public mutating func recoverReleasedHoldKey() -> RoutedShortcutEvent? {
    guard pressedConfiguredKeys.remove(holdShortcut.keyCode) != nil else { return nil }
    return .holdUp
  }

  public var holdKeyIsPressed: Bool { pressedConfiguredKeys.contains(holdShortcut.keyCode) }
}
