import Foundation
import XCTest

@testable import MicMuteCore

final class OverlayPlacementTests: XCTestCase {
  func testNotchedDisplayClearsHardwareSafeAreaWhenMenuBarIsHidden() {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let panel = CGSize(width: 340, height: 128)

    let origin = OverlayPlacement.centeredOrigin(
      panelSize: panel,
      screenFrame: screen,
      visibleFrame: screen,
      safeAreaTop: 38
    )

    XCTAssertEqual(origin.x, 586)
    XCTAssertEqual(origin.y, 408)
    XCTAssertLessThanOrEqual(origin.y + panel.height, screen.maxY - 38 - 24)
  }

  func testVisibleMenuBarAndHardwareSafeAreaUseMoreRestrictiveTopEdge() {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let visible = CGRect(x: 0, y: 0, width: 1512, height: 930)
    let panel = CGSize(width: 340, height: 164)

    let origin = OverlayPlacement.centeredOrigin(
      panelSize: panel,
      screenFrame: screen,
      visibleFrame: visible,
      safeAreaTop: 38
    )

    XCTAssertEqual(origin.x, 586)
    XCTAssertEqual(origin.y, 383)
    XCTAssertLessThanOrEqual(origin.y + panel.height, visible.maxY - 24)
  }

  func testSecondaryDisplayWithNegativeOriginUsesThatDisplaysCenter() {
    let screen = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
    let visible = CGRect(x: -1920, y: 0, width: 1920, height: 1055)

    let origin = OverlayPlacement.centeredOrigin(
      panelSize: CGSize(width: 340, height: 128),
      screenFrame: screen,
      visibleFrame: visible,
      safeAreaTop: 0
    )

    XCTAssertEqual(origin, CGPoint(x: -1130, y: 464))
  }

  func testNarrowDisplayCentersWithoutLeavingItsVisibleFrame() {
    let screen = CGRect(x: 100, y: 50, width: 360, height: 640)

    let origin = OverlayPlacement.centeredOrigin(
      panelSize: CGSize(width: 340, height: 128),
      screenFrame: screen,
      visibleFrame: screen,
      safeAreaTop: 0
    )

    XCTAssertEqual(origin.x, 110)
    XCTAssertEqual(origin.y, 306)
  }
}
