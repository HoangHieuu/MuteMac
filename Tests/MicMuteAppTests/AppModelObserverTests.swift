import MicMuteCore
import XCTest

@testable import MicMute

@MainActor
final class AppModelObserverTests: XCTestCase {
  func testAggregateObserverKeepsVerifiedMuteEnforcedWhileSnapshotIsPending() {
    let status = MicrophoneStatus(
      state: .mutedByStreamDeactivation,
      device: nil,
      controlMode: .allInputDevices,
      mechanism: .allInputDevices,
      canToggle: true,
      pendingRestoration: true
    )

    XCTAssertTrue(AppModel.shouldReinforceAggregateMute(for: status))
  }

  func testAggregateObserverDoesNotRestartMuteAfterFailedUnmute() {
    let status = MicrophoneStatus(
      state: .operationFailed,
      device: nil,
      controlMode: .allInputDevices,
      mechanism: .allInputDevices,
      detail: "The exact restore state is still pending.",
      canToggle: true,
      pendingRestoration: true
    )

    XCTAssertFalse(AppModel.shouldReinforceAggregateMute(for: status))
  }
}
