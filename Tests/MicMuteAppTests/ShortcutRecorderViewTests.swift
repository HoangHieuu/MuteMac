import AppKit
import MicMuteCore
import XCTest

@testable import MicMute

@MainActor
final class ShortcutRecorderViewTests: XCTestCase {
  func testCommandEIsCapturedAsAKeyEquivalentWhileRecording() throws {
    let recorder = RecorderView(frame: NSRect(x: 0, y: 0, width: 154, height: 30))
    var captured: KeyboardShortcut?
    recorder.captureHandler = { captured = $0 }
    XCTAssertTrue(recorder.accessibilityPerformPress())

    let event = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: .command,
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        characters: "e",
        charactersIgnoringModifiers: "e",
        isARepeat: false,
        keyCode: 14
      )
    )

    XCTAssertTrue(recorder.performKeyEquivalent(with: event))
    XCTAssertEqual(captured, KeyboardShortcut(keyCode: 14, modifiers: [.command]))
  }

  func testOverlayPlacementIsContainedByThisMacsSafeVisibleFrame() throws {
    let screen = try XCTUnwrap(NSScreen.main)
    let panelSize = CGSize(width: 340, height: 164)
    let origin = OverlayPlacement.centeredOrigin(
      panelSize: panelSize,
      screenFrame: screen.frame,
      visibleFrame: screen.visibleFrame,
      safeAreaTop: screen.safeAreaInsets.top
    )
    let panelFrame = CGRect(origin: origin, size: panelSize)
    var safeFrame = screen.visibleFrame.intersection(screen.frame)
    safeFrame.size.height =
      min(safeFrame.maxY, screen.frame.maxY - screen.safeAreaInsets.top) - safeFrame.minY

    XCTAssertTrue(safeFrame.insetBy(dx: 24, dy: 24).contains(panelFrame))
  }
}
