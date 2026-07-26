import Foundation
import XCTest

@testable import MicMuteCore

final class PersistenceDiagnosticsAndIntegrationTests: XCTestCase {
  func testPreferencesRoundTripAndDefaultsMatchSpecification() throws {
    let defaults = AppPreferences.defaults
    XCTAssertFalse(defaults.launchAtLogin)
    XCTAssertTrue(defaults.showOverlay)
    XCTAssertFalse(defaults.playFeedbackSounds)
    XCTAssertEqual(defaults.toggleShortcut, .defaultToggle)
    XCTAssertEqual(defaults.holdShortcut, .defaultHold)
    XCTAssertEqual(defaults.controlMode, .allInputDevices)

    let decoded = try JSONDecoder().decode(
      AppPreferences.self, from: JSONEncoder().encode(defaults))
    XCTAssertEqual(decoded, defaults)
  }

  func testPreferencesDecodeOlderPayloadWithCurrentSafeDefaults() throws {
    let legacy = try JSONSerialization.data(
      withJSONObject: [
        "showOverlay": false,
        "hasCompletedOnboarding": true,
      ])

    let decoded = try JSONDecoder().decode(AppPreferences.self, from: legacy)

    XCTAssertFalse(decoded.showOverlay)
    XCTAssertTrue(decoded.hasCompletedOnboarding)
    XCTAssertFalse(decoded.launchAtLogin)
    XCTAssertFalse(decoded.playFeedbackSounds)
    XCTAssertTrue(decoded.showDetailedErrorOverlays)
    XCTAssertEqual(decoded.toggleShortcut, .defaultToggle)
    XCTAssertEqual(decoded.holdShortcut, .defaultHold)
    XCTAssertEqual(decoded.controlMode, .allInputDevices)
  }

  func testAtomicFileSnapshotStorePersistsAndRemovesByDeviceUID() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("MicMuteSnapshotTests-\(UUID().uuidString)", isDirectory: true)
    let file = directory.appendingPathComponent("snapshots.json")
    defer { try? FileManager.default.removeItem(at: directory) }
    let snapshot = VolumeSnapshot(
      deviceUID: "durable-device",
      mechanism: .masterVolumeFallback,
      masterVolume: 0.62,
      channelSignature: "",
      reason: .toggle
    ).markingRestorationStarted()
    let otherSnapshot = VolumeSnapshot(
      deviceUID: "other-device",
      mechanism: .perChannelVolumeFallback,
      channelVolumes: [1: 0.2, 2: 0.8],
      channelSignature: "1,2",
      reason: .hold
    )

    let first = FileVolumeSnapshotStore(fileURL: file, migrateLegacyUserDefaults: false)
    try await first.save(snapshot)
    try await first.save(otherSnapshot)
    let second = FileVolumeSnapshotStore(fileURL: file, migrateLegacyUserDefaults: false)
    let restored = await second.snapshot(for: snapshot.deviceUID)
    XCTAssertEqual(restored, snapshot)
    let otherRestored = await second.snapshot(for: otherSnapshot.deviceUID)
    XCTAssertEqual(otherRestored, otherSnapshot)
    let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
    XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)

    try await second.remove(deviceUID: snapshot.deviceUID)
    let third = FileVolumeSnapshotStore(fileURL: file, migrateLegacyUserDefaults: false)
    let removed = await third.snapshot(for: snapshot.deviceUID)
    XCTAssertNil(removed)
    let retained = await third.snapshot(for: otherSnapshot.deviceUID)
    XCTAssertEqual(retained, otherSnapshot)
  }

  func testAtomicFileSnapshotStoreLoadsLegacySnapshotData() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("MicMuteMigrationTests-\(UUID().uuidString)", isDirectory: true)
    let file = directory.appendingPathComponent("snapshots.json")
    defer { try? FileManager.default.removeItem(at: directory) }
    let snapshot = VolumeSnapshot(
      deviceUID: "legacy-device",
      mechanism: .masterVolumeFallback,
      masterVolume: 0.49,
      channelSignature: "",
      reason: .toggle
    )
    let data = try JSONEncoder().encode([snapshot.deviceUID: snapshot])

    let migrated = FileVolumeSnapshotStore(
      fileURL: file,
      migrateLegacyUserDefaults: false,
      legacySnapshotData: data
    )

    let restored = await migrated.snapshot(for: snapshot.deviceUID)
    XCTAssertEqual(restored, snapshot)
  }

  func testDiagnosticsAreBoundedAndHashDeviceIdentifiers() async {
    let logger = DiagnosticLogger(capacity: 2)
    await logger.record("first", category: "test", deviceUID: "private-device")
    await logger.record("second", category: "test", deviceUID: "private-device")
    await logger.record("third", category: "test", deviceUID: "private-device")

    let records = await logger.snapshot()
    let export = await logger.exportText(appVersion: "test", systemDescription: "macOS")
    XCTAssertEqual(records.count, 2)
    XCTAssertEqual(records.first?.event, "second")
    XCTAssertFalse(export.contains("private-device"))
    XCTAssertTrue(export.contains(DiagnosticLogger.hash("private-device")))
    XCTAssertTrue(
      export.contains("no audio, typed text, application content, URLs, or meeting data"))
  }

  func testDiagnosticsDiscardFieldsOutsidePrivacyAllowlist() async {
    let logger = DiagnosticLogger()
    await logger.record(
      "shortcut-result",
      category: "test",
      fields: [
        "action": "toggle",
        "typedText": "private sentence",
        "browserURL": "https://private.example/meeting",
        "windowTitle": "Confidential review",
      ]
    )

    let records = await logger.snapshot()
    let export = await logger.exportText(appVersion: "test", systemDescription: "macOS")

    XCTAssertEqual(records.first?.fields, ["action": "toggle"])
    XCTAssertFalse(export.contains("private sentence"))
    XCTAssertFalse(export.contains("private.example"))
    XCTAssertFalse(export.contains("Confidential review"))
  }

  func testCoreAudioEnumerationIsNonMutatingAndReturnsOnlyInputs() throws {
    let hardware = CoreAudioHardware()
    let devices = try hardware.inputDevices()
    XCTAssertEqual(Set(devices.map(\.uid)).count, devices.count)
    XCTAssertTrue(devices.allSatisfy { $0.inputChannelCount > 0 })
    XCTAssertTrue(devices.allSatisfy { !$0.uid.isEmpty && !$0.name.isEmpty })
  }

  func testCoreAudioObserversRegisterAndStopWithoutChangingDeviceState() throws {
    let hardware = CoreAudioHardware()
    let before = try hardware.inputDevices()

    try hardware.startObserving { _ in }
    hardware.stopObserving()

    let after = try hardware.inputDevices()
    XCTAssertEqual(after, before)
  }
}
