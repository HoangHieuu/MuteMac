import AppKit
import MicMuteCore
import XCTest

@testable import MicMute

final class StatusPresentationTests: XCTestCase {
  func testEveryMenuStatusSymbolExistsOnTheMinimumSupportedSystem() {
    let states: [MicrophoneState] = [
      .unmuted,
      .mutedNative,
      .mutedByStreamDeactivation,
      .mutedByVolumeFallback,
      .deviceDisconnected,
      .noInputDevice,
      .unsupportedDevice,
      .permissionRequired,
      .operationFailed,
      .unknown,
    ]

    for state in states {
      XCTAssertNotNil(
        NSImage(systemSymbolName: state.systemImage, accessibilityDescription: nil),
        "Missing SF Symbol: \(state.systemImage)"
      )
    }
  }
}
