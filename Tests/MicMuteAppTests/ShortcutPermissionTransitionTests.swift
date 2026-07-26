import XCTest

@testable import MicMute

final class ShortcutPermissionTransitionTests: XCTestCase {
  func testDetectsNewGrant() {
    XCTAssertEqual(
      ShortcutPermissionTransition(previous: false, current: true),
      .granted)
  }

  func testDetectsRevocation() {
    XCTAssertEqual(
      ShortcutPermissionTransition(previous: true, current: false),
      .revoked)
  }

  func testIgnoresStablePermissionState() {
    XCTAssertEqual(
      ShortcutPermissionTransition(previous: false, current: false),
      .unchanged)
    XCTAssertEqual(
      ShortcutPermissionTransition(previous: true, current: true),
      .unchanged)
  }
}
