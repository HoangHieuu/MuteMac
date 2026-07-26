import Carbon.HIToolbox
import Foundation

public enum RegisteredShortcutFailure: Error, LocalizedError, Equatable, Sendable {
  case registrationFailed(OSStatus)

  public var errorDescription: String? {
    switch self {
    case .registrationFailed:
      "The toggle shortcut could not be registered. macOS or another app may already be using it."
    }
  }
}

public final class RegisteredToggleShortcutMonitor: @unchecked Sendable {
  static let signature = OSType(0x4D4D_5554)  // MMUT
  static let identifier = UInt32(1)

  private var shortcut: KeyboardShortcut
  private var hotKey: EventHotKeyRef?
  private var eventHandler: EventHandlerRef?
  private var handler: (@Sendable () -> Void)?
  private let lock = NSLock()
  private var keyIsPressed = false

  public init(shortcut: KeyboardShortcut) {
    self.shortcut = shortcut
  }

  deinit { stop() }

  public var isRegistered: Bool { hotKey != nil }

  public func update(shortcut: KeyboardShortcut) {
    self.shortcut = shortcut
  }

  public func start(handler: @escaping @Sendable () -> Void) throws {
    stop()
    self.handler = handler

    let eventTypes = [
      EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard),
        eventKind: UInt32(kEventHotKeyPressed)
      ),
      EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard),
        eventKind: UInt32(kEventHotKeyReleased)
      ),
    ]
    let callback: EventHandlerUPP = { _, event, userData in
      guard let event, let userData else { return OSStatus(eventNotHandledErr) }
      var identifier = EventHotKeyID(signature: 0, id: 0)
      let readStatus = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &identifier
      )
      guard readStatus == noErr,
        identifier.signature == RegisteredToggleShortcutMonitor.signature,
        identifier.id == RegisteredToggleShortcutMonitor.identifier
      else {
        return OSStatus(eventNotHandledErr)
      }
      let monitor = Unmanaged<RegisteredToggleShortcutMonitor>.fromOpaque(userData)
        .takeUnretainedValue()
      if monitor.receiveHotKeyEvent(kind: GetEventKind(event)) {
        monitor.handler?()
      }
      return noErr
    }

    let installStatus = eventTypes.withUnsafeBufferPointer { types in
      InstallEventHandler(
        GetApplicationEventTarget(),
        callback,
        types.count,
        types.baseAddress,
        Unmanaged.passUnretained(self).toOpaque(),
        &eventHandler
      )
    }
    guard installStatus == noErr else {
      stop()
      throw RegisteredShortcutFailure.registrationFailed(installStatus)
    }

    let hotKeyID = EventHotKeyID(signature: Self.signature, id: Self.identifier)
    let registrationStatus = RegisterEventHotKey(
      UInt32(shortcut.keyCode),
      shortcut.modifiers.carbonFlags,
      hotKeyID,
      GetApplicationEventTarget(),
      0,
      &hotKey
    )
    guard registrationStatus == noErr else {
      stop()
      throw RegisteredShortcutFailure.registrationFailed(registrationStatus)
    }
  }

  public func stop() {
    if let hotKey { UnregisterEventHotKey(hotKey) }
    hotKey = nil
    if let eventHandler { RemoveEventHandler(eventHandler) }
    eventHandler = nil
    handler = nil
    lock.lock()
    keyIsPressed = false
    lock.unlock()
  }

  func receiveHotKeyEvent(kind: UInt32) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    if kind == UInt32(kEventHotKeyReleased) {
      keyIsPressed = false
      return false
    }
    guard kind == UInt32(kEventHotKeyPressed), !keyIsPressed else { return false }
    keyIsPressed = true
    return true
  }
}

extension ShortcutModifiers {
  var carbonFlags: UInt32 {
    var flags: UInt32 = 0
    if contains(.command) { flags |= UInt32(cmdKey) }
    if contains(.control) { flags |= UInt32(controlKey) }
    if contains(.option) { flags |= UInt32(optionKey) }
    if contains(.shift) { flags |= UInt32(shiftKey) }
    return flags
  }
}
