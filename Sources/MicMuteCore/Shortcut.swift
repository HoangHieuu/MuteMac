import CoreGraphics
import Foundation

public struct ShortcutModifiers: OptionSet, Codable, Hashable, Sendable {
  public let rawValue: UInt

  public init(rawValue: UInt) {
    self.rawValue = rawValue
  }

  public static let command = ShortcutModifiers(rawValue: 1 << 0)
  public static let control = ShortcutModifiers(rawValue: 1 << 1)
  public static let option = ShortcutModifiers(rawValue: 1 << 2)
  public static let shift = ShortcutModifiers(rawValue: 1 << 3)

  public static let supported: ShortcutModifiers = [.command, .control, .option, .shift]

  public init(flags: CGEventFlags) {
    var value: ShortcutModifiers = []
    if flags.contains(.maskCommand) { value.insert(.command) }
    if flags.contains(.maskControl) { value.insert(.control) }
    if flags.contains(.maskAlternate) { value.insert(.option) }
    if flags.contains(.maskShift) { value.insert(.shift) }
    self = value
  }

  public var eventFlags: CGEventFlags {
    var flags: CGEventFlags = []
    if contains(.command) { flags.insert(.maskCommand) }
    if contains(.control) { flags.insert(.maskControl) }
    if contains(.option) { flags.insert(.maskAlternate) }
    if contains(.shift) { flags.insert(.maskShift) }
    return flags
  }

  public var displayParts: [String] {
    var parts: [String] = []
    if contains(.control) { parts.append("⌃") }
    if contains(.option) { parts.append("⌥") }
    if contains(.shift) { parts.append("⇧") }
    if contains(.command) { parts.append("⌘") }
    return parts
  }
}

public struct KeyboardShortcut: Codable, Hashable, Sendable {
  public let keyCode: UInt16
  public let modifiers: ShortcutModifiers

  public init(keyCode: UInt16, modifiers: ShortcutModifiers) {
    self.keyCode = keyCode
    self.modifiers = modifiers
  }

  public static let defaultToggle = KeyboardShortcut(keyCode: 46, modifiers: [.control, .option])
  public static let defaultHold = KeyboardShortcut(keyCode: 49, modifiers: [.control, .option])

  public var displayName: String {
    (modifiers.displayParts + [Self.keyName(for: keyCode)]).joined()
  }

  public static func keyName(for keyCode: UInt16) -> String {
    let names: [UInt16: String] = [
      0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
      8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
      16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6",
      23: "5", 24: "=", 25: "9", 26: "7", 27: "−", 28: "8", 29: "0",
      30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 37: "L",
      38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
      45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space", 50: "`", 51: "Delete",
      36: "Return", 64: "F17", 65: "Keypad .", 67: "Keypad ×", 69: "Keypad +",
      71: "Keypad Clear", 75: "Keypad ÷", 76: "Keypad Enter", 78: "Keypad −",
      79: "F18", 80: "F19", 81: "Keypad =", 82: "Keypad 0", 83: "Keypad 1",
      84: "Keypad 2", 85: "Keypad 3", 86: "Keypad 4", 87: "Keypad 5",
      88: "Keypad 6", 89: "Keypad 7", 90: "F20", 91: "Keypad 8",
      92: "Keypad 9", 96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8",
      101: "F9", 103: "F11", 105: "F13", 106: "F16", 107: "F14", 109: "F10",
      111: "F12", 113: "F15", 115: "Home", 116: "Page Up", 117: "Forward Delete",
      118: "F4", 119: "End", 120: "F2", 121: "Page Down", 122: "F1", 123: "←",
      124: "→", 125: "↓", 126: "↑",
    ]
    return names[keyCode] ?? "Key \(keyCode)"
  }
}

public enum ShortcutValidation: Equatable, Sendable {
  case valid
  case warning(String)
  case invalid(String)

  public var canSave: Bool {
    if case .invalid = self { return false }
    return true
  }
}

public enum ShortcutValidator {
  private static let supportedKeyCodes: Set<UInt16> = [
    // A-Z on the ANSI hardware-key layout.
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17,
    31, 32, 34, 35, 37, 38, 40, 45, 46,
    // Number row 0-9 and common punctuation.
    18, 19, 20, 21, 22, 23, 25, 26, 28, 29,
    24, 27, 30, 33, 39, 41, 42, 43, 44, 47, 50,
    // Standard trigger and navigation keys. Escape remains the recorder's cancel action.
    36, 48, 49, 51, 115, 116, 117, 119, 121, 123, 124, 125, 126,
    // F1-F20.
    64, 79, 80, 90, 96, 97, 98, 99, 100, 101, 103, 105, 106, 107, 109, 111,
    113, 118, 120, 122,
    // Numeric keypad.
    65, 67, 69, 71, 75, 76, 78, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 92,
  ]

  public static func validate(_ shortcut: KeyboardShortcut, other: KeyboardShortcut? = nil)
    -> ShortcutValidation
  {
    guard !shortcut.modifiers.isEmpty else {
      return .invalid("Add Command, Control, Option, or Shift to the shortcut.")
    }
    guard shortcut.modifiers.subtracting(.supported).isEmpty else {
      return .invalid("Fn, Globe, Caps Lock, and media modifiers are not supported.")
    }
    guard supportedKeyCodes.contains(shortcut.keyCode), shortcut.keyCode != 57 else {
      return .invalid("That trigger key is not supported.")
    }
    if shortcut == other {
      return .invalid("Toggle and hold-to-mute shortcuts must be different.")
    }

    let reserved: Set<KeyboardShortcut> = [
      KeyboardShortcut(keyCode: 49, modifiers: [.command]),
      KeyboardShortcut(keyCode: 12, modifiers: [.command]),
      KeyboardShortcut(keyCode: 13, modifiers: [.command]),
      KeyboardShortcut(keyCode: 14, modifiers: [.command]),
      KeyboardShortcut(keyCode: 4, modifiers: [.command]),
      KeyboardShortcut(keyCode: 46, modifiers: [.command]),
      KeyboardShortcut(keyCode: 48, modifiers: [.command]),
      KeyboardShortcut(keyCode: 20, modifiers: [.command, .shift]),
      KeyboardShortcut(keyCode: 21, modifiers: [.command, .shift]),
      KeyboardShortcut(keyCode: 23, modifiers: [.command, .shift]),
      KeyboardShortcut(keyCode: 123, modifiers: [.control]),
      KeyboardShortcut(keyCode: 124, modifiers: [.control]),
      KeyboardShortcut(keyCode: 125, modifiers: [.control]),
      KeyboardShortcut(keyCode: 126, modifiers: [.control]),
    ]
    if reserved.contains(shortcut) {
      return .warning("macOS or many applications commonly use this shortcut.")
    }
    return .valid
  }
}
