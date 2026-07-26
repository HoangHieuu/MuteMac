import CoreGraphics
import XCTest

@testable import MicMuteCore

final class StateAndShortcutTests: XCTestCase {
  func testHoldFromUnmutedRestoresOnlyAfterSuccessfulMute() {
    var machine = HoldStateMachine()
    let status = status(.unmuted)

    XCTAssertEqual(machine.begin(status: status), .mute)
    XCTAssertEqual(machine.begin(status: status), .ignoreRepeatedKeyDown)
    machine.markMuteApplied(true)
    XCTAssertEqual(machine.end(), .restoreUnmuted(deviceUID: "device"))
    XCTAssertEqual(machine.end(), .noActiveSession)
  }

  func testHoldFromAlreadyMutedKeepsMuted() {
    var machine = HoldStateMachine()
    XCTAssertEqual(machine.begin(status: status(.mutedNative)), .keepMuted)
    XCTAssertEqual(machine.end(), .keepMuted)
  }

  func testFailedHoldMuteDoesNotAttemptUnmute() {
    var machine = HoldStateMachine()
    XCTAssertEqual(machine.begin(status: status(.unmuted)), .mute)
    machine.markMuteApplied(false)
    XCTAssertEqual(machine.end(), .keepMuted)
  }

  func testLaterEnforcementFailureDoesNotForgetSuccessfulHoldMute() {
    var machine = HoldStateMachine()
    XCTAssertEqual(machine.begin(status: status(.unmuted)), .mute)
    machine.markMuteApplied(true)
    machine.markMuteApplied(false)
    XCTAssertEqual(machine.end(), .restoreUnmuted(deviceUID: "device"))
  }

  func testMuteCompletingAfterQuickReleaseRestoresImmediately() {
    XCTAssertEqual(
      HoldStateMachine.resolveMuteCompletion(
        holdIsStillActive: false,
        muteSucceeded: true,
        deviceUID: "device"
      ),
      .restoreImmediately(deviceUID: "device")
    )
    XCTAssertEqual(
      HoldStateMachine.resolveMuteCompletion(
        holdIsStillActive: true,
        muteSucceeded: true,
        deviceUID: "device"
      ),
      .maintainHold
    )
    XCTAssertEqual(
      HoldStateMachine.resolveMuteCompletion(
        holdIsStillActive: false,
        muteSucceeded: false,
        deviceUID: "device"
      ),
      .ignore
    )
  }

  func testHoldCanRestoreOldDeviceThenTrackNewDeviceState() {
    var machine = HoldStateMachine()
    XCTAssertEqual(machine.begin(status: status(.unmuted, uid: "old")), .mute)
    machine.markMuteApplied(true)
    XCTAssertEqual(machine.end(), .restoreUnmuted(deviceUID: "old"))
    XCTAssertEqual(machine.begin(status: status(.mutedNative, uid: "new")), .keepMuted)
    XCTAssertEqual(machine.end(), .keepMuted)
  }

  func testShortcutRouterFiltersUnrelatedEventsAndAutoRepeat() {
    var router = ShortcutEventRouter(toggleShortcut: .defaultToggle, holdShortcut: .defaultHold)

    XCTAssertNil(router.keyDown(keyCode: 0, modifiers: [.control], isAutoRepeat: false))
    XCTAssertEqual(
      router.keyDown(keyCode: 46, modifiers: [.control, .option], isAutoRepeat: false), .toggle)
    XCTAssertNil(router.keyDown(keyCode: 46, modifiers: [.control, .option], isAutoRepeat: true))
    XCTAssertNil(router.keyUp(keyCode: 46))
    XCTAssertEqual(
      router.keyDown(keyCode: 49, modifiers: [.control, .option], isAutoRepeat: false), .holdDown)
    XCTAssertEqual(router.keyUp(keyCode: 49), .holdUp)
  }

  func testLostKeyUpRecoveryEmitsOneHoldRelease() {
    var router = ShortcutEventRouter(toggleShortcut: .defaultToggle, holdShortcut: .defaultHold)
    XCTAssertEqual(
      router.keyDown(keyCode: 49, modifiers: [.control, .option], isAutoRepeat: false), .holdDown)
    XCTAssertEqual(router.recoverReleasedHoldKey(), .holdUp)
    XCTAssertNil(router.recoverReleasedHoldKey())
  }

  func testShortcutValidationRejectsDuplicatesAndModifierlessKeys() {
    XCTAssertEqual(
      ShortcutValidator.validate(.defaultToggle, other: .defaultToggle),
      .invalid("Toggle and hold-to-mute shortcuts must be different.")
    )
    let modifierless = KeyboardShortcut(keyCode: 46, modifiers: [])
    XCTAssertFalse(ShortcutValidator.validate(modifierless).canSave)
    XCTAssertTrue(ShortcutValidator.validate(.defaultHold, other: .defaultToggle).canSave)
  }

  func testShortcutValidationAcceptsCommandEAndExpandedTriggerFamilies() {
    let commandE = KeyboardShortcut(keyCode: 14, modifiers: [.command])
    let optionComma = KeyboardShortcut(keyCode: 43, modifiers: [.option])
    let shiftF13 = KeyboardShortcut(keyCode: 105, modifiers: [.shift])
    let controlKeypadOne = KeyboardShortcut(keyCode: 83, modifiers: [.control])

    XCTAssertEqual(
      ShortcutValidator.validate(commandE),
      .warning("macOS or many applications commonly use this shortcut.")
    )
    XCTAssertEqual(commandE.displayName, "⌘E")
    XCTAssertTrue(ShortcutValidator.validate(optionComma).canSave)
    XCTAssertEqual(optionComma.displayName, "⌥,")
    XCTAssertTrue(ShortcutValidator.validate(shiftF13).canSave)
    XCTAssertEqual(shiftF13.displayName, "⇧F13")
    XCTAssertTrue(ShortcutValidator.validate(controlKeypadOne).canSave)
    XCTAssertEqual(controlKeypadOne.displayName, "⌃Keypad 1")
  }

  func testShortcutValidationStillRejectsEscapeCapsLockAndModifierOnlyKeyCodes() {
    let unsupportedCodes: [UInt16] = [53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    for keyCode in unsupportedCodes {
      XCTAssertFalse(
        ShortcutValidator.validate(KeyboardShortcut(keyCode: keyCode, modifiers: [.command]))
          .canSave
      )
    }
  }

  func testTenThousandSimulatedHoldTransitions() {
    var machine = HoldStateMachine()
    for _ in 0..<10_000 {
      XCTAssertEqual(machine.begin(status: status(.unmuted)), .mute)
      machine.markMuteApplied(true)
      XCTAssertEqual(machine.end(), .restoreUnmuted(deviceUID: "device"))
    }
    XCTAssertNil(machine.session)
  }

  private func status(_ state: MicrophoneState, uid: String = "device") -> MicrophoneStatus {
    let device = TestDevice.native(uid: uid)
    return MicrophoneStatus(
      state: state,
      device: device,
      controlMode: .followSystemDefault,
      mechanism: .nativeMute,
      canToggle: true,
      lastVerifiedAt: Date()
    )
  }
}
