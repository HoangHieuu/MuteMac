import Carbon.HIToolbox
import XCTest

@testable import MicMuteCore

@MainActor
final class RegisteredToggleShortcutMonitorTests: XCTestCase {
  func testCarbonModifierMappingPreservesEverySupportedModifier() {
    let flags: ShortcutModifiers = [.command, .control, .option, .shift]

    XCTAssertEqual(
      flags.carbonFlags,
      UInt32(cmdKey | controlKey | optionKey | shiftKey)
    )
  }

  func testRegistersAConfiguredGlobalToggleWithoutInputMonitoring() throws {
    let shortcut = KeyboardShortcut(
      keyCode: 90,
      modifiers: [.command, .control]
    )
    let monitor = RegisteredToggleShortcutMonitor(shortcut: shortcut)
    defer { monitor.stop() }

    try monitor.start {}

    XCTAssertTrue(monitor.isRegistered)
  }

  func testIgnoresKeyRepeatUntilTheRegisteredHotKeyIsReleased() {
    let monitor = RegisteredToggleShortcutMonitor(shortcut: .defaultToggle)

    XCTAssertTrue(monitor.receiveHotKeyEvent(kind: UInt32(kEventHotKeyPressed)))
    XCTAssertFalse(monitor.receiveHotKeyEvent(kind: UInt32(kEventHotKeyPressed)))
    XCTAssertFalse(monitor.receiveHotKeyEvent(kind: UInt32(kEventHotKeyReleased)))
    XCTAssertTrue(monitor.receiveHotKeyEvent(kind: UInt32(kEventHotKeyPressed)))
  }

  func testRegisteredCarbonEventReachesTheToggleHandler() throws {
    let monitor = RegisteredToggleShortcutMonitor(
      shortcut: KeyboardShortcut(keyCode: 90, modifiers: [.command, .shift])
    )
    defer { monitor.stop() }
    let handled = expectation(description: "Registered toggle callback")
    try monitor.start { handled.fulfill() }

    var event: EventRef?
    XCTAssertEqual(
      CreateEvent(
        nil,
        OSType(kEventClassKeyboard),
        UInt32(kEventHotKeyPressed),
        0,
        EventAttributes(kEventAttributeNone),
        &event
      ),
      noErr
    )
    let createdEvent = try XCTUnwrap(event)
    var identifier = EventHotKeyID(
      signature: RegisteredToggleShortcutMonitor.signature,
      id: RegisteredToggleShortcutMonitor.identifier
    )
    XCTAssertEqual(
      SetEventParameter(
        createdEvent,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        MemoryLayout<EventHotKeyID>.size,
        &identifier
      ),
      noErr
    )

    XCTAssertEqual(SendEventToEventTarget(createdEvent, GetApplicationEventTarget()), noErr)
    wait(for: [handled], timeout: 1)
  }
}
