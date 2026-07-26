import CoreGraphics
import Foundation

public enum ShortcutMonitorFailure: Error, LocalizedError, Equatable, Sendable {
  case permissionRequired
  case eventTapCreationFailed

  public var errorDescription: String? {
    switch self {
    case .permissionRequired:
      "Input Monitoring permission is required for hold-to-mute. Toggle and manual control remain available."
    case .eventTapCreationFailed:
      "The global shortcut listener could not be created. Open Settings to retry."
    }
  }
}

public final class GlobalShortcutMonitor: @unchecked Sendable {
  private let lock = NSLock()
  private var router: ShortcutEventRouter
  private var eventTap: CFMachPort?
  private var runLoopSource: CFRunLoopSource?
  private var watchdog: DispatchSourceTimer?
  private var handler: (@Sendable (RoutedShortcutEvent) -> Void)?
  private var failureHandler: (@Sendable (ShortcutMonitorFailure) -> Void)?

  public init(toggleShortcut: KeyboardShortcut, holdShortcut: KeyboardShortcut) {
    router = ShortcutEventRouter(toggleShortcut: toggleShortcut, holdShortcut: holdShortcut)
  }

  deinit { stop() }

  public var hasPermission: Bool { CGPreflightListenEventAccess() }

  @discardableResult
  public func requestPermission() -> Bool {
    CGRequestListenEventAccess()
  }

  public func update(toggle: KeyboardShortcut, hold: KeyboardShortcut) {
    lock.lock()
    router = ShortcutEventRouter(toggleShortcut: toggle, holdShortcut: hold)
    lock.unlock()
  }

  public func start(
    handler: @escaping @Sendable (RoutedShortcutEvent) -> Void,
    onFailure: @escaping @Sendable (ShortcutMonitorFailure) -> Void
  ) throws {
    stop()
    guard hasPermission else {
      onFailure(.permissionRequired)
      throw ShortcutMonitorFailure.permissionRequired
    }
    self.handler = handler
    failureHandler = onFailure

    let mask =
      CGEventMask(1 << CGEventType.keyDown.rawValue)
      | CGEventMask(1 << CGEventType.keyUp.rawValue)
    let callback: CGEventTapCallBack = { _, type, event, userInfo in
      guard let userInfo else { return Unmanaged.passUnretained(event) }
      let monitor = Unmanaged<GlobalShortcutMonitor>.fromOpaque(userInfo).takeUnretainedValue()
      return monitor.receive(type: type, event: event)
    }
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap,
        place: .headInsertEventTap,
        options: .listenOnly,
        eventsOfInterest: mask,
        callback: callback,
        userInfo: Unmanaged.passUnretained(self).toOpaque()
      )
    else {
      onFailure(.eventTapCreationFailed)
      throw ShortcutMonitorFailure.eventTapCreationFailed
    }
    eventTap = tap
    let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    runLoopSource = source
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    startWatchdog()
  }

  public func stop() {
    watchdog?.cancel()
    watchdog = nil
    if let source = runLoopSource {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
    }
    runLoopSource = nil
    if let eventTap { CFMachPortInvalidate(eventTap) }
    eventTap = nil
    handler = nil
    failureHandler = nil
  }

  public func recoverAfterWake() throws {
    guard let handler, let failureHandler else { return }
    try start(handler: handler, onFailure: failureHandler)
  }

  public func recoverActiveHold() {
    lock.lock()
    let event = router.recoverReleasedHoldKey()
    lock.unlock()
    if let event { handler?(event) }
  }

  private func receive(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
      return Unmanaged.passUnretained(event)
    }
    let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
    let routed: RoutedShortcutEvent?
    lock.lock()
    if type == .keyDown {
      routed = router.keyDown(
        keyCode: keyCode,
        modifiers: ShortcutModifiers(flags: event.flags),
        isAutoRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0
      )
    } else if type == .keyUp {
      routed = router.keyUp(keyCode: keyCode)
    } else {
      routed = nil
    }
    lock.unlock()
    if let routed, routed != .toggle { handler?(routed) }
    return Unmanaged.passUnretained(event)
  }

  private func startWatchdog() {
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + .milliseconds(300), repeating: .milliseconds(300))
    timer.setEventHandler { [weak self] in
      guard let self else { return }
      self.lock.lock()
      let shortcut = self.router.holdShortcut
      let markedPressed = self.router.holdKeyIsPressed
      self.lock.unlock()
      guard markedPressed else { return }
      let physicallyPressed = CGEventSource.keyState(
        .combinedSessionState, key: CGKeyCode(shortcut.keyCode))
      guard !physicallyPressed else { return }
      self.recoverActiveHold()
    }
    watchdog = timer
    timer.resume()
  }
}
