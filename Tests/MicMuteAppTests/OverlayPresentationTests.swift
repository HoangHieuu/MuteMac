import AppKit
import MicMuteCore
import SwiftUI
import XCTest

@testable import MicMute

@MainActor
final class OverlayPresentationTests: XCTestCase {
  func testSettingsStoreMigratesFollowDefaultToAllSystemInputsOnce() throws {
    let suiteName = "MicMuteSettingsMigrationTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    var previous = AppPreferences.defaults
    previous.controlMode = .followSystemDefault
    defaults.set(try JSONEncoder().encode(previous), forKey: "appPreferences.v1")

    let migrated = SettingsStore(defaults: defaults)

    XCTAssertEqual(migrated.preferences.controlMode, .allInputDevices)
    XCTAssertTrue(defaults.bool(forKey: "didAdoptAllInputControl.v1"))
  }

  func testSettingsStorePreservesExplicitPinnedSelectionDuringMigration() throws {
    let suiteName = "MicMuteSettingsPinnedMigrationTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    var previous = AppPreferences.defaults
    previous.controlMode = .pinned(uid: "chosen-input")
    defaults.set(try JSONEncoder().encode(previous), forKey: "appPreferences.v1")

    let migrated = SettingsStore(defaults: defaults)

    XCTAssertEqual(migrated.preferences.controlMode, .pinned(uid: "chosen-input"))
    XCTAssertTrue(defaults.bool(forKey: "didAdoptAllInputControl.v1"))
  }

  func testVerifiedStatesUseDifferentWordsIconsAndTones() {
    let live = OverlayPresentation(
      status: status(.unmuted),
      intent: .unmute,
      detailedErrors: true
    )
    let muted = OverlayPresentation(
      status: status(.mutedByStreamDeactivation),
      intent: .mute,
      detailedErrors: true
    )

    XCTAssertEqual(live.headline, "LIVE")
    XCTAssertEqual(live.systemImage, "mic.fill")
    XCTAssertEqual(live.tone, .live)
    XCTAssertEqual(live.verification, "VERIFIED · INPUT ON")
    XCTAssertEqual(muted.headline, "MUTED")
    XCTAssertEqual(muted.systemImage, "mic.slash.fill")
    XCTAssertEqual(muted.tone, .muted)
    XCTAssertEqual(muted.verification, "VERIFIED · INPUT OFF")
  }

  func testLegacyVolumeMinimumIsNeverPresentedAsVerifiedMute() {
    let attenuated = OverlayPresentation(
      status: status(
        .mutedByVolumeFallback,
        detail: "Minimum input gain is attenuation, not verified silence."
      ),
      intent: .mute,
      detailedErrors: true
    )

    XCTAssertEqual(attenuated.headline, "MUTE NOT VERIFIED")
    XCTAssertTrue(attenuated.verification.contains("MAY BE LIVE"))
    XCTAssertEqual(attenuated.tone, .warning)
    XCTAssertTrue(attenuated.isFailure)
  }

  func testFailuresNameTheAttemptedActionAndUnsafePossibility() {
    let failedStatus = status(.operationFailed, detail: "The device rejected the write.")
    let mute = OverlayPresentation(
      status: failedStatus,
      intent: .mute,
      detailedErrors: true
    )
    let unmute = OverlayPresentation(
      status: failedStatus,
      intent: .unmute,
      detailedErrors: true
    )

    XCTAssertEqual(mute.headline, "MUTE FAILED")
    XCTAssertTrue(mute.verification.contains("MAY BE LIVE"))
    XCTAssertEqual(unmute.headline, "UNMUTE FAILED")
    XCTAssertTrue(unmute.verification.contains("MAY BE MUTED"))
    XCTAssertNotEqual(mute.accessibilityLabel, unmute.accessibilityLabel)
  }

  func testOverlaySymbolsResolveOnTheMinimumSupportedSystem() {
    for presentation in [
      OverlayPresentation(status: status(.unmuted), intent: .unmute, detailedErrors: true),
      OverlayPresentation(status: status(.mutedNative), intent: .mute, detailedErrors: true),
      OverlayPresentation(
        status: status(.operationFailed),
        intent: .mute,
        detailedErrors: true
      ),
    ] {
      XCTAssertNotNil(
        NSImage(
          systemSymbolName: presentation.systemImage,
          accessibilityDescription: nil
        ),
        "Missing SF Symbol: \(presentation.systemImage)"
      )
    }
  }

  func testRendersStateCardsForVisualInspection() throws {
    let failedStatus = status(.operationFailed, detail: "The microphone rejected the change.")
    // Render at the exact geometry the presenter uses so the checked-in
    // preview stays a truthful record of the shipped overlay.
    let presentations = [
      OverlayPresentation(status: status(.unmuted), intent: .unmute, detailedErrors: true),
      OverlayPresentation(status: status(.mutedNative), intent: .mute, detailedErrors: true),
      OverlayPresentation(status: failedStatus, intent: .mute, detailedErrors: true),
      OverlayPresentation(status: failedStatus, intent: .unmute, detailedErrors: true),
    ]
    let preview = VStack(spacing: 18) {
      ForEach(Array(presentations.enumerated()), id: \.offset) { _, presentation in
        OverlayView(presentation: presentation)
          .frame(width: presentation.panelSize.width, height: presentation.panelSize.height)
      }
    }
    .padding(24)
    .background(Color(red: 0.035, green: 0.039, blue: 0.046))

    let hostingView = NSHostingView(rootView: preview)
    hostingView.frame = NSRect(x: 0, y: 0, width: 388, height: 680)
    hostingView.layoutSubtreeIfNeeded()
    let representation = try XCTUnwrap(
      hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds)
    )
    hostingView.cacheDisplay(in: hostingView.bounds, to: representation)
    let png = try XCTUnwrap(representation.representation(using: .png, properties: [:]))
    let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
      .appending(path: "build/validation", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try png.write(to: directory.appending(path: "overlay-state-preview.png"), options: .atomic)

    XCTAssertGreaterThan(png.count, 10_000)
  }

  private func status(_ state: MicrophoneState, detail: String? = nil) -> MicrophoneStatus {
    MicrophoneStatus(
      state: state,
      device: AudioDeviceDescriptor(
        id: 1,
        uid: "test-microphone",
        name: "MacBook Pro Microphone",
        transport: "Built-in",
        inputChannelCount: 1,
        capabilities: AudioDeviceCapabilities(hasNativeMute: true, nativeMuteWritable: true)
      ),
      controlMode: .followSystemDefault,
      mechanism: .nativeMute,
      detail: detail,
      canToggle: true
    )
  }
}
