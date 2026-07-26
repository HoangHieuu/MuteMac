import XCTest

@testable import MicMuteCore

final class MicrophoneControllerTests: XCTestCase {
  func testStartupRefreshReadsWithoutWriting() async {
    let device = TestDevice.nativeOnly()
    let hardware = MockAudioHardware(devices: [device])
    hardware.nativeMute[device.id] = true
    let controller = MicrophoneController(
      hardware: hardware, snapshots: InMemoryVolumeSnapshotStore())

    let status = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)

    XCTAssertEqual(status.state, .mutedNative)
    XCTAssertEqual(hardware.nativeWriteCount, 0)
    XCTAssertEqual(hardware.masterWriteCount, 0)
  }

  func testNativeMuteUsesReadBackAndIsIdempotent() async {
    let device = TestDevice.native()
    let hardware = MockAudioHardware(devices: [device])
    let controller = MicrophoneController(
      hardware: hardware, snapshots: InMemoryVolumeSnapshotStore())

    let muted = await controller.setMuted(true, reason: .toggle)
    let repeated = await controller.setMuted(true, reason: .toggle)
    let unmuted = await controller.setMuted(false, reason: .toggle)

    XCTAssertEqual(muted.state, .mutedNative)
    XCTAssertEqual(repeated.state, .mutedNative)
    XCTAssertEqual(unmuted.state, .unmuted)
    XCTAssertEqual(hardware.nativeWriteCount, 2)
  }

  func testStrictPolicyRejectsWritableStreamsWithoutCrossProcessProof() async {
    let stream = TestDevice.inputStream(id: 4051)
    let device = AudioDeviceDescriptor(
      id: 405,
      uid: "unproven-stream-device",
      name: "Unproven Stream Mic",
      inputChannelCount: 1,
      inputStreams: [stream],
      capabilities: AudioDeviceCapabilities()
    )
    let hardware = MockAudioHardware(devices: [device])
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: InMemoryVolumeSnapshotStore()
    )

    let result = await controller.setMuted(true, reason: .toggle)

    XCTAssertEqual(DeviceMutingPolicy.preferredMechanism(for: device), .unsupported)
    XCTAssertEqual(result.state, .unsupportedDevice)
    XCTAssertEqual(result.mechanism, .unsupported)
    XCTAssertFalse(result.state.isVerifiedMuted)
    XCTAssertEqual(hardware.inputStreamWriteCount, 0)
  }

  func testLegacyStreamSnapshotOnNativeDeviceMigratesOnExplicitUnmute() async {
    let stream = TestDevice.inputStream(id: 4061, isActive: false)
    let device = TestDevice.native(
      id: 406,
      uid: "native-with-legacy-stream-snapshot",
      inputStreams: [stream]
    )
    let snapshot = VolumeSnapshot(
      deviceUID: device.uid,
      mechanism: .inputStreamDeactivation,
      channelSignature: device.capabilities.channelSignature,
      reason: .toggle,
      inputStreamStates: [stream.topologyKey: true],
      inputStreamSignature: device.inputStreamSignature,
      inputStreamPhase: .muted
    )
    let hardware = MockAudioHardware(devices: [device])
    hardware.nativeMute[device.id] = true
    let snapshots = InMemoryVolumeSnapshotStore(snapshots: [device.uid: snapshot])
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let observed = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
    let restored = await controller.setMuted(false, reason: .toggle)

    XCTAssertEqual(observed.state, .mutedNative)
    XCTAssertTrue(observed.pendingRestoration)
    XCTAssertEqual(restored.state, .unmuted)
    XCTAssertEqual(restored.mechanism, .nativeMute)
    XCTAssertFalse(hardware.nativeMute[device.id] ?? true)
    XCTAssertTrue(hardware.inputStreamActive[stream.id] ?? false)
    let finalSnapshot = await snapshots.snapshot(for: device.uid)
    XCTAssertNil(finalSnapshot)
  }

  func testLegacyStreamSnapshotWithoutNativeProofIsNotReportedMuted() async {
    let stream = TestDevice.inputStream(id: 4071, isActive: false)
    let device = AudioDeviceDescriptor(
      id: 407,
      uid: "legacy-stream-only-device",
      name: "Legacy Stream Mic",
      inputChannelCount: 1,
      inputStreams: [stream],
      capabilities: AudioDeviceCapabilities()
    )
    let snapshot = VolumeSnapshot(
      deviceUID: device.uid,
      mechanism: .inputStreamDeactivation,
      channelSignature: device.capabilities.channelSignature,
      reason: .toggle,
      inputStreamStates: [stream.topologyKey: true],
      inputStreamSignature: device.inputStreamSignature,
      inputStreamPhase: .muted
    )
    let hardware = MockAudioHardware(devices: [device])
    let snapshots = InMemoryVolumeSnapshotStore(snapshots: [device.uid: snapshot])
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let observed = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)

    XCTAssertEqual(observed.state, .operationFailed)
    XCTAssertEqual(observed.mechanism, .unsupported)
    XCTAssertFalse(observed.state.isVerifiedMuted)
    XCTAssertTrue(observed.pendingRestoration)
    XCTAssertTrue(observed.canToggle)
  }

  func testNativeMuteTakesPriorityForBuiltInInputAcrossRestart() async {
    let inputStream = TestDevice.inputStream(id: 4101)
    let device = TestDevice.native(
      id: 41,
      uid: "BuiltInHeadphoneInputDevice",
      name: "External Microphone",
      inputStreams: [inputStream]
    )
    let hardware = MockAudioHardware(devices: [device])
    hardware.nativeMute[device.id] = true
    hardware.masterVolume[device.id] = 0.64
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let initial = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
    let muted = await controller.setMuted(true, reason: .toggle)
    let saved = await snapshots.snapshot(for: device.uid)
    let restarted = MicrophoneController(hardware: hardware, snapshots: snapshots)
    let observedAfterRestart = await restarted.refresh(preserveLogicalMuteOnDeviceChange: false)
    let restored = await restarted.setMuted(false, reason: .toggle)

    XCTAssertEqual(initial.state, .mutedNative)
    XCTAssertEqual(initial.mechanism, .nativeMute)
    XCTAssertEqual(muted.state, .mutedNative)
    XCTAssertEqual(muted.mechanism, .nativeMute)
    XCTAssertEqual(hardware.masterVolume[device.id] ?? -1, 0.64, accuracy: 0.0001)
    XCTAssertNil(saved)
    XCTAssertEqual(observedAfterRestart.state, .mutedNative)
    XCTAssertEqual(observedAfterRestart.mechanism, .nativeMute)
    XCTAssertEqual(restored.state, .unmuted)
    XCTAssertEqual(restored.mechanism, .nativeMute)
    XCTAssertTrue(hardware.inputStreamActive[inputStream.id] ?? false)
    XCTAssertFalse(hardware.nativeMute[device.id] ?? true)
    XCTAssertEqual(hardware.nativeWriteCount, 1)
    XCTAssertEqual(hardware.masterWriteCount, 0)
  }

  func testBuiltInMicrophoneUsesNativeMuteEvenWithWritableStreams() async {
    let inputStream = TestDevice.inputStream(id: 4201)
    let device = TestDevice.native(
      id: 42,
      uid: "BuiltInMicrophoneDevice",
      name: "MacBook Pro Microphone",
      inputStreams: [inputStream]
    )
    let hardware = MockAudioHardware(devices: [device])
    hardware.masterVolume[device.id] = 0.72
    let controller = MicrophoneController(
      hardware: hardware, snapshots: InMemoryVolumeSnapshotStore())

    let muted = await controller.setMuted(true, reason: .toggle)

    XCTAssertEqual(muted.state, .mutedNative)
    XCTAssertEqual(muted.mechanism, .nativeMute)
    XCTAssertEqual(hardware.nativeWriteCount, 1)
    XCTAssertTrue(hardware.inputStreamActive[inputStream.id] ?? false)
    XCTAssertEqual(hardware.masterVolume[device.id] ?? -1, 0.72, accuracy: 0.0001)
    XCTAssertEqual(hardware.masterWriteCount, 0)
  }

  func testInputStreamDeactivationPreservesExactStatesAcrossRepeatAndRestart() async {
    let active = TestDevice.inputStream(id: 7101, startingChannel: 1, isActive: true)
    let inactive = TestDevice.inputStream(id: 7102, startingChannel: 2, isActive: false)
    let device = TestDevice.verifiedProviderStreams(id: 71, streams: [active, inactive])
    let hardware = MockAudioHardware(devices: [device])
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let muted = await controller.setMuted(true, reason: .toggle)
    let firstSnapshot = await snapshots.snapshot(for: device.uid)
    let repeated = await controller.setMuted(true, reason: .toggle)
    let repeatedSnapshot = await snapshots.snapshot(for: device.uid)
    let remappedActive = TestDevice.inputStream(id: 7111, startingChannel: 1, isActive: false)
    let remappedInactive = TestDevice.inputStream(id: 7112, startingChannel: 2, isActive: false)
    hardware.devices = [
      TestDevice.verifiedProviderStreams(
        id: device.id,
        uid: device.uid,
        name: device.name,
        streams: [remappedActive, remappedInactive]
      )
    ]
    hardware.inputStreamActive[remappedActive.id] = false
    hardware.inputStreamActive[remappedInactive.id] = false
    let restarted = MicrophoneController(hardware: hardware, snapshots: snapshots)
    let observedAfterRestart = await restarted.refresh(preserveLogicalMuteOnDeviceChange: false)
    let restored = await restarted.setMuted(false, reason: .toggle)
    let finalSnapshot = await snapshots.snapshot(for: device.uid)

    XCTAssertEqual(muted.state, .mutedByStreamDeactivation)
    XCTAssertEqual(muted.mechanism, .inputStreamDeactivation)
    XCTAssertTrue(muted.state.isVerifiedMuted)
    XCTAssertEqual(repeated.state, .mutedByStreamDeactivation)
    XCTAssertEqual(
      firstSnapshot?.inputStreamStates,
      [active.topologyKey: true, inactive.topologyKey: false]
    )
    XCTAssertEqual(repeatedSnapshot, firstSnapshot)
    XCTAssertFalse(hardware.inputStreamActive[active.id] ?? true)
    XCTAssertFalse(hardware.inputStreamActive[inactive.id] ?? true)
    XCTAssertEqual(observedAfterRestart.state, .mutedByStreamDeactivation)
    XCTAssertEqual(observedAfterRestart.mechanism, .inputStreamDeactivation)
    XCTAssertEqual(restored.state, .unmuted)
    XCTAssertEqual(restored.mechanism, .inputStreamDeactivation)
    XCTAssertTrue(hardware.inputStreamActive[remappedActive.id] ?? false)
    XCTAssertFalse(hardware.inputStreamActive[remappedInactive.id] ?? true)
    XCTAssertNil(finalSnapshot)
  }

  func testIdleInputStreamMutePersistsIntentAndReMutesAfterRestart() async {
    let stream = TestDevice.inputStream(id: 7121, isActive: false)
    let device = TestDevice.verifiedProviderStreams(id: 712, streams: [stream])
    let hardware = MockAudioHardware(devices: [device])
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let muted = await controller.setMuted(true, reason: .toggle)
    let saved = await snapshots.snapshot(for: device.uid)

    // A new recording client can activate an otherwise idle stream after the
    // original mute transaction and after MicMute itself has restarted.
    hardware.inputStreamActive[stream.id] = true
    let restarted = MicrophoneController(hardware: hardware, snapshots: snapshots)
    let observed = await restarted.refresh(preserveLogicalMuteOnDeviceChange: false)
    let restored = await restarted.setMuted(false, reason: .toggle)

    XCTAssertEqual(muted.state, .mutedByStreamDeactivation)
    XCTAssertEqual(saved?.inputStreamStates, [stream.topologyKey: false])
    XCTAssertEqual(saved?.inputStreamPhase, .muted)
    XCTAssertEqual(observed.state, .mutedByStreamDeactivation)
    XCTAssertFalse(hardware.inputStreamActive[stream.id] ?? true)
    XCTAssertEqual(restored.state, .unmuted)
    XCTAssertFalse(hardware.inputStreamActive[stream.id] ?? true)
    let removed = await snapshots.snapshot(for: device.uid)
    XCTAssertNil(removed)
  }

  func testIgnoredInputStreamWriteNeverReportsMutedAndRollsBackChangedStreams() async {
    let first = TestDevice.inputStream(id: 7201, startingChannel: 1)
    let ignored = TestDevice.inputStream(id: 7202, startingChannel: 2)
    let device = TestDevice.verifiedProviderStreams(id: 72, streams: [first, ignored])
    let hardware = MockAudioHardware(devices: [device])
    hardware.ignoredInputStreamWriteIDs = [ignored.id]
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let result = await controller.setMuted(true, reason: .toggle)
    let retained = await snapshots.snapshot(for: device.uid)

    XCTAssertEqual(result.state, .operationFailed)
    XCTAssertFalse(result.state.isVerifiedMuted)
    XCTAssertTrue(hardware.inputStreamActive[first.id] ?? false)
    XCTAssertTrue(hardware.inputStreamActive[ignored.id] ?? false)
    XCTAssertNil(retained)
  }

  func testInputStreamWriteFailureNeverReportsMutedAndRollsBackChangedStreams() async {
    let first = TestDevice.inputStream(id: 7301, startingChannel: 1)
    let failing = TestDevice.inputStream(id: 7302, startingChannel: 2)
    let device = TestDevice.verifiedProviderStreams(id: 73, streams: [first, failing])
    let hardware = MockAudioHardware(devices: [device])
    hardware.inputStreamWriteFailuresRemaining[failing.id] = 1
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let result = await controller.setMuted(true, reason: .toggle)
    let retained = await snapshots.snapshot(for: device.uid)

    XCTAssertEqual(result.state, .operationFailed)
    XCTAssertFalse(result.state.isVerifiedMuted)
    XCTAssertTrue(hardware.inputStreamActive[first.id] ?? false)
    XCTAssertTrue(hardware.inputStreamActive[failing.id] ?? false)
    XCTAssertNil(retained)
  }

  func testInputStreamReboundAtStabilityReadNeverReportsMuted() async {
    let stream = TestDevice.inputStream(id: 7401)
    let device = TestDevice.verifiedProviderStreams(id: 74, streams: [stream])
    let hardware = MockAudioHardware(devices: [device])
    // Initial read, post-persistence race check, then an inactive read that
    // rebounds during the stability confirmation.
    hardware.scriptedInputStreamReads[stream.id] = [true, true, false, true]
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let result = await controller.setMuted(true, reason: .toggle)
    let retained = await snapshots.snapshot(for: device.uid)

    XCTAssertEqual(result.state, .operationFailed)
    XCTAssertFalse(result.state.isVerifiedMuted)
    XCTAssertGreaterThanOrEqual(hardware.inputStreamReadCounts[stream.id] ?? 0, 3)
    XCTAssertTrue(hardware.inputStreamActive[stream.id] ?? false)
    XCTAssertNil(retained)
  }

  func testInputStreamStateChangeAfterSnapshotPreventsAnyMuteWrite() async {
    let stream = TestDevice.inputStream(id: 7451)
    let device = TestDevice.verifiedProviderStreams(id: 745, streams: [stream])
    let hardware = MockAudioHardware(devices: [device])
    hardware.scriptedInputStreamReads[stream.id] = [true, false]
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let result = await controller.setMuted(true, reason: .toggle)
    let retained = await snapshots.snapshot(for: device.uid)

    XCTAssertEqual(result.state, .operationFailed)
    XCTAssertFalse(result.state.isVerifiedMuted)
    XCTAssertEqual(hardware.inputStreamWriteCount, 0)
    XCTAssertTrue(
      result.detail?.contains("changed while recovery metadata was being saved") == true
    )
    XCTAssertNil(retained)
  }

  func testAllInputModeCombinesNativeAndExplicitlyVerifiedStreamProvider() async {
    let native = TestDevice.nativeOnly(id: 81, uid: "native-system-input")
    let builtInStream = TestDevice.inputStream(id: 8201)
    let builtIn = TestDevice.native(
      id: 82,
      uid: "BuiltInHeadphoneInputDevice",
      name: "External Microphone",
      inputStreams: [builtInStream]
    )
    let providerStream = TestDevice.inputStream(id: 8301)
    let provider = TestDevice.verifiedProviderStreams(
      id: 83,
      uid: "verified-stream-provider",
      name: "Verified Provider Microphone",
      transport: "Explicit test provider",
      streams: [providerStream]
    )
    let hardware = MockAudioHardware(devices: [native, builtIn, provider])
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: snapshots,
      controlMode: .allInputDevices
    )

    let muted = await controller.setMuted(true, reason: .toggle)
    let nativeAfterMute = hardware.nativeMute[native.id] ?? false
    let builtInNativeAfterMute = hardware.nativeMute[builtIn.id] ?? false
    let builtInActiveAfterMute = hardware.inputStreamActive[builtInStream.id] ?? true
    let providerActiveAfterMute = hardware.inputStreamActive[providerStream.id] ?? true
    let nativeWritesAfterMute = hardware.nativeWriteCount
    let restored = await controller.setMuted(false, reason: .toggle)
    let finalSnapshots = await snapshots.allSnapshots()

    XCTAssertEqual(muted.state, .mutedByStreamDeactivation)
    XCTAssertEqual(muted.mechanism, .allInputDevices)
    XCTAssertTrue(muted.state.isVerifiedMuted)
    XCTAssertTrue(nativeAfterMute)
    XCTAssertTrue(builtInNativeAfterMute)
    XCTAssertTrue(builtInActiveAfterMute)
    XCTAssertFalse(providerActiveAfterMute)
    XCTAssertEqual(nativeWritesAfterMute, 2)
    XCTAssertEqual(restored.state, .unmuted)
    XCTAssertFalse(hardware.nativeMute[native.id] ?? true)
    XCTAssertTrue(hardware.inputStreamActive[builtInStream.id] ?? false)
    XCTAssertTrue(hardware.inputStreamActive[providerStream.id] ?? false)
    XCTAssertTrue(finalSnapshots.isEmpty)
  }

  func testContinuityStyleStreamOnlyDeviceIsUnsupportedAndNeverWritten() async {
    let stream = TestDevice.inputStream(id: 8311)
    let continuity = AudioDeviceDescriptor(
      id: 831,
      uid: "continuity-unverified-stream-only",
      name: "iPhone Microphone",
      transport: "Continuity Capture (wireless)",
      inputChannelCount: 1,
      inputStreams: [stream],
      capabilities: AudioDeviceCapabilities()
    )
    let hardware = MockAudioHardware(devices: [continuity])
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: InMemoryVolumeSnapshotStore()
    )

    let result = await controller.setMuted(true, reason: .toggle)

    XCTAssertEqual(result.state, .unsupportedDevice)
    XCTAssertEqual(result.mechanism, .unsupported)
    XCTAssertFalse(result.state.isVerifiedMuted)
    XCTAssertEqual(hardware.inputStreamWriteCount, 0)
    XCTAssertTrue(hardware.inputStreamActive[stream.id] ?? false)
  }

  func testWritableNativeMuteIsUsedWithoutStreamTopology() async {
    let device = TestDevice.native(
      id: 84,
      uid: "BuiltInHeadphoneInputDevice",
      name: "External Microphone"
    )
    let hardware = MockAudioHardware(devices: [device])
    hardware.masterVolume[device.id] = 0.68
    let controller = MicrophoneController(
      hardware: hardware, snapshots: InMemoryVolumeSnapshotStore())

    let result = await controller.setMuted(true, reason: .toggle)

    XCTAssertEqual(result.state, .mutedNative)
    XCTAssertEqual(result.mechanism, .nativeMute)
    XCTAssertTrue(result.state.isVerifiedMuted)
    XCTAssertEqual(hardware.nativeWriteCount, 1)
    XCTAssertEqual(hardware.masterWriteCount, 0)
    XCTAssertEqual(hardware.masterVolume[device.id] ?? -1, 0.68, accuracy: 0.0001)
  }

  func testNativeMuteWinsOverPartiallyWritableStreamTopology() async {
    let stream = TestDevice.inputStream(id: 8451, isActiveWritable: false)
    let device = TestDevice.native(
      id: 845,
      uid: "third-party-microphone",
      inputStreams: [stream]
    )
    let hardware = MockAudioHardware(devices: [device])
    hardware.nativeMute[device.id] = false
    let controller = MicrophoneController(
      hardware: hardware, snapshots: InMemoryVolumeSnapshotStore())

    let result = await controller.setMuted(true, reason: .toggle)

    XCTAssertEqual(result.state, .mutedNative)
    XCTAssertEqual(result.mechanism, .nativeMute)
    XCTAssertTrue(result.state.isVerifiedMuted)
    XCTAssertEqual(hardware.nativeWriteCount, 1)
    XCTAssertTrue(hardware.inputStreamActive[stream.id] ?? false)
  }

  func testToggleReportsTheExactRequestedTransition() async {
    let device = TestDevice.native()
    let hardware = MockAudioHardware(devices: [device])
    let controller = MicrophoneController(
      hardware: hardware, snapshots: InMemoryVolumeSnapshotStore())

    let mute = await controller.toggleWithIntent()
    let unmute = await controller.toggleWithIntent()

    XCTAssertEqual(mute.intent, .mute)
    XCTAssertEqual(mute.status.state, .mutedNative)
    XCTAssertEqual(unmute.intent, .unmute)
    XCTAssertEqual(unmute.status.state, .unmuted)
  }

  func testNativeVerificationFailureNeverReportsMuted() async {
    let device = TestDevice.nativeOnly()
    let hardware = MockAudioHardware(devices: [device])
    hardware.ignoreNativeWrites = true
    let controller = MicrophoneController(
      hardware: hardware, snapshots: InMemoryVolumeSnapshotStore())

    let status = await controller.setMuted(true, reason: .toggle)

    XCTAssertEqual(status.state, .operationFailed)
    XCTAssertFalse(status.state.isVerifiedMuted)
    XCTAssertTrue(status.detail?.contains("verified") == true)
    XCTAssertEqual(status.device?.uid, device.uid)
    XCTAssertTrue(status.canToggle)
  }

  func testUnstableNativeMuteDoesNotFallBackToMinimumInputGain() async {
    let device = TestDevice.native()
    let hardware = MockAudioHardware(devices: [device])
    hardware.ignoreNativeWrites = true
    hardware.masterVolume[device.id] = 0.61
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let result = await controller.setMuted(true, reason: .toggle)
    let saved = await snapshots.snapshot(for: device.uid)

    XCTAssertEqual(result.state, .operationFailed)
    XCTAssertFalse(result.state.isVerifiedMuted)
    XCTAssertEqual(hardware.masterWriteCount, 0)
    XCTAssertEqual(hardware.masterVolume[device.id] ?? -1, 0.61, accuracy: 0.0001)
    XCTAssertNil(saved)
  }

  func testMinimumInputGainWithoutWritableStreamsIsNotReportedMuted() async {
    let device = TestDevice.master()
    let hardware = MockAudioHardware(devices: [device])
    hardware.masterVolume[device.id] = 0
    let controller = MicrophoneController(
      hardware: hardware, snapshots: InMemoryVolumeSnapshotStore())

    let status = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)

    XCTAssertEqual(status.state, .unsupportedDevice)
    XCTAssertEqual(status.mechanism, .unsupported)
    XCTAssertFalse(status.state.isVerifiedMuted)
    XCTAssertFalse(status.canToggle)
    XCTAssertEqual(hardware.masterWriteCount, 0)
  }

  func testMuteRefusesToWriteWhenDurableSnapshotCannotBeSaved() async {
    let stream = TestDevice.inputStream(id: 7501)
    let device = TestDevice.verifiedProviderStreams(id: 75, streams: [stream])
    let hardware = MockAudioHardware(devices: [device])
    let unwritable = URL(fileURLWithPath: "/dev/null/MicMute/snapshots.json")
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: FileVolumeSnapshotStore(
        fileURL: unwritable,
        migrateLegacyUserDefaults: false
      )
    )

    let status = await controller.setMuted(true, reason: .toggle)

    XCTAssertEqual(status.state, .operationFailed)
    XCTAssertFalse(status.state.isVerifiedMuted)
    XCTAssertEqual(hardware.inputStreamWriteCount, 0)
    XCTAssertTrue(hardware.inputStreamActive[stream.id] ?? false)
    XCTAssertTrue(status.detail?.contains("persist safe volume-restoration metadata") == true)
  }

  func testMuteDoesNotOverwriteCorruptRestorationFile() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("MicMuteCorruptStoreTests-\(UUID().uuidString)", isDirectory: true)
    let file = directory.appendingPathComponent("snapshots.json")
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let corruptData = Data("not valid restoration JSON".utf8)
    try corruptData.write(to: file, options: .atomic)
    let stream = TestDevice.inputStream(id: 7601)
    let device = TestDevice.verifiedProviderStreams(id: 76, streams: [stream])
    let hardware = MockAudioHardware(devices: [device])
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: FileVolumeSnapshotStore(
        fileURL: file,
        migrateLegacyUserDefaults: false
      )
    )

    let status = await controller.setMuted(true, reason: .toggle)

    XCTAssertEqual(status.state, .operationFailed)
    XCTAssertEqual(hardware.inputStreamWriteCount, 0)
    XCTAssertTrue(hardware.inputStreamActive[stream.id] ?? false)
    XCTAssertTrue(status.detail?.contains("unreadable or invalid") == true)
    XCTAssertEqual(try Data(contentsOf: file), corruptData)
  }

  func testLegacyMasterSnapshotIsPendingUnverifiedAndRecoversAfterRestart() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("MicMuteRecoveryTests-\(UUID().uuidString)", isDirectory: true)
    let file = directory.appendingPathComponent("snapshots.json")
    defer { try? FileManager.default.removeItem(at: directory) }
    let device = TestDevice.master()
    let hardware = MockAudioHardware(devices: [device])
    hardware.masterVolume[device.id] = 0
    let initialStore = FileVolumeSnapshotStore(fileURL: file, migrateLegacyUserDefaults: false)
    try await initialStore.save(
      VolumeSnapshot(
        deviceUID: device.uid,
        mechanism: .masterVolumeFallback,
        masterVolume: 0.58,
        channelSignature: device.capabilities.channelSignature,
        reason: .toggle
      )
    )

    let restarted = MicrophoneController(
      hardware: hardware,
      snapshots: FileVolumeSnapshotStore(fileURL: file, migrateLegacyUserDefaults: false)
    )
    let observed = await restarted.refresh(preserveLogicalMuteOnDeviceChange: false)
    let restored = await restarted.setMuted(false, reason: .toggle)

    XCTAssertEqual(observed.state, .operationFailed)
    XCTAssertFalse(observed.state.isVerifiedMuted)
    XCTAssertTrue(observed.pendingRestoration)
    XCTAssertTrue(observed.canToggle)
    XCTAssertEqual(restored.state, .unmuted)
    XCTAssertEqual(hardware.masterVolume[device.id] ?? -1, 0.58, accuracy: 0.0001)
    let finalStore = FileVolumeSnapshotStore(fileURL: file, migrateLegacyUserDefaults: false)
    let finalSnapshot = await finalStore.snapshot(for: device.uid)
    XCTAssertNil(finalSnapshot)
  }

  func testFailedLegacyMasterRestoreRemainsPendingAndRetryable() async {
    let device = TestDevice.master()
    let hardware = MockAudioHardware(devices: [device])
    hardware.masterVolume[device.id] = 0
    let snapshot = VolumeSnapshot(
      deviceUID: device.uid,
      mechanism: .masterVolumeFallback,
      masterVolume: 0.64,
      channelSignature: device.capabilities.channelSignature,
      reason: .toggle
    )
    let snapshots = InMemoryVolumeSnapshotStore(snapshots: [device.uid: snapshot])
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)
    hardware.ignoreMasterRestoreWrites = true

    let failed = await controller.setMuted(false, reason: .toggle)
    let observed = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)

    XCTAssertEqual(failed.state, .operationFailed)
    XCTAssertTrue(failed.pendingRestoration)
    XCTAssertNil(failed.lastVerifiedState)
    XCTAssertEqual(observed.state, .operationFailed)
    XCTAssertTrue(observed.pendingRestoration)
    let retained = await snapshots.snapshot(for: device.uid)
    XCTAssertNotNil(retained)

    hardware.ignoreMasterRestoreWrites = false
    let retried = await controller.setMuted(false, reason: .toggle)
    XCTAssertEqual(retried.state, .unmuted)
    XCTAssertFalse(retried.pendingRestoration)
    XCTAssertEqual(hardware.masterVolume[device.id] ?? -1, 0.64, accuracy: 0.0001)
  }

  func testExternalVolumeChangeOutsideHoldIsAuthoritative() async {
    let device = TestDevice.master()
    let hardware = MockAudioHardware(devices: [device])
    hardware.masterVolume[device.id] = 0.33
    let snapshot = VolumeSnapshot(
      deviceUID: device.uid,
      mechanism: .masterVolumeFallback,
      masterVolume: 0.71,
      channelSignature: device.capabilities.channelSignature,
      reason: .toggle
    )
    let snapshots = InMemoryVolumeSnapshotStore(snapshots: [device.uid: snapshot])
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)
    let observed = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)

    XCTAssertEqual(observed.state, .unmuted)
    XCTAssertFalse(observed.pendingRestoration)
    XCTAssertEqual(observed.lastVerifiedState, .unmuted)
    let removed = await snapshots.snapshot(for: device.uid)
    XCTAssertNil(removed)
  }

  func testLegacyPerChannelSnapshotRestoresEachChannel() async {
    let device = TestDevice.channels()
    let hardware = MockAudioHardware(devices: [device])
    hardware.channelVolume[device.id] = [1: 0, 2: 0]
    let snapshot = VolumeSnapshot(
      deviceUID: device.uid,
      mechanism: .perChannelVolumeFallback,
      channelVolumes: [1: 0.22, 2: 0.81],
      channelSignature: device.capabilities.channelSignature,
      reason: .hold
    )
    let snapshots = InMemoryVolumeSnapshotStore(snapshots: [device.uid: snapshot])
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let unmuted = await controller.setMuted(false, reason: .hold)

    XCTAssertEqual(unmuted.state, .unmuted)
    XCTAssertEqual(hardware.channelVolume[device.id]?[1] ?? -1, 0.22, accuracy: 0.0001)
    XCTAssertEqual(hardware.channelVolume[device.id]?[2] ?? -1, 0.81, accuracy: 0.0001)
  }

  func testPartialChannelRestoreSurvivesRefreshAndRetry() async {
    let device = TestDevice.channels()
    let hardware = MockAudioHardware(devices: [device])
    hardware.channelVolume[device.id] = [1: 0, 2: 0]
    let snapshot = VolumeSnapshot(
      deviceUID: device.uid,
      mechanism: .perChannelVolumeFallback,
      channelVolumes: [1: 0.26, 2: 0.82],
      channelSignature: device.capabilities.channelSignature,
      reason: .toggle
    )
    let snapshots = InMemoryVolumeSnapshotStore(snapshots: [device.uid: snapshot])
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)
    hardware.failChannelRestoreChannels = [2]

    let failed = await controller.setMuted(false, reason: .toggle)
    let restarted = MicrophoneController(hardware: hardware, snapshots: snapshots)
    let observed = await restarted.refresh(preserveLogicalMuteOnDeviceChange: false)

    XCTAssertEqual(failed.state, .operationFailed)
    XCTAssertTrue(failed.pendingRestoration)
    XCTAssertNil(failed.lastVerifiedState)
    XCTAssertEqual(observed.state, .operationFailed)
    XCTAssertTrue(observed.pendingRestoration)
    XCTAssertTrue(observed.detail?.contains("partially restored") == true)
    let retained = await snapshots.snapshot(for: device.uid)
    XCTAssertEqual(retained?.channelVolumes, [1: 0.26, 2: 0.82])
    XCTAssertNotNil(retained?.restorationStartedAt)

    hardware.failChannelRestoreChannels = []
    let retried = await restarted.setMuted(false, reason: .toggle)

    XCTAssertEqual(retried.state, .unmuted)
    XCTAssertFalse(retried.pendingRestoration)
    XCTAssertEqual(hardware.channelVolume[device.id]?[1] ?? -1, 0.26, accuracy: 0.0001)
    XCTAssertEqual(hardware.channelVolume[device.id]?[2] ?? -1, 0.82, accuracy: 0.0001)
    let removed = await snapshots.snapshot(for: device.uid)
    XCTAssertNil(removed)
  }

  func testChangedChannelLayoutBlocksUnsafeRestore() async {
    let original = TestDevice.channels(channels: [1, 2])
    let hardware = MockAudioHardware(devices: [original])
    hardware.channelVolume[original.id] = [1: 0, 2: 0]
    let snapshot = VolumeSnapshot(
      deviceUID: original.uid,
      mechanism: .perChannelVolumeFallback,
      channelVolumes: [1: 0.4, 2: 0.6],
      channelSignature: original.capabilities.channelSignature,
      reason: .toggle
    )
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: InMemoryVolumeSnapshotStore(snapshots: [original.uid: snapshot])
    )
    hardware.devices = [
      TestDevice.channels(id: original.id, uid: original.uid, channels: [1, 2, 3])
    ]
    hardware.channelVolume[original.id]?[3] = 0

    let status = await controller.setMuted(false, reason: .toggle)

    XCTAssertEqual(status.state, .operationFailed)
    XCTAssertTrue(status.detail?.contains("channel layout") == true)
  }

  func testHoldMuteUsesStreamSnapshotAndRestoresOriginalState() async {
    let stream = TestDevice.inputStream(id: 7701)
    let device = TestDevice.verifiedProviderStreams(id: 77, streams: [stream])
    let hardware = MockAudioHardware(devices: [device])
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let muted = await controller.setMuted(true, reason: .hold)
    let saved = await snapshots.snapshot(for: device.uid)
    let restored = await controller.setMuted(false, reason: .hold)

    XCTAssertEqual(muted.state, .mutedByStreamDeactivation)
    XCTAssertEqual(saved?.reason, .hold)
    XCTAssertEqual(saved?.inputStreamStates, [stream.topologyKey: true])
    XCTAssertEqual(restored.state, .unmuted)
    XCTAssertTrue(hardware.inputStreamActive[stream.id] ?? false)
  }

  func testInterruptedStreamMuteSnapshotRecoversAfterRestart() async {
    let first = TestDevice.inputStream(id: 7751, startingChannel: 1, isActive: false)
    let second = TestDevice.inputStream(id: 7752, startingChannel: 2, isActive: true)
    let device = TestDevice.verifiedProviderStreams(id: 775, streams: [first, second])
    let snapshot = VolumeSnapshot(
      deviceUID: device.uid,
      mechanism: .inputStreamDeactivation,
      channelSignature: device.capabilities.channelSignature,
      reason: .toggle,
      inputStreamStates: [
        first.topologyKey: true,
        second.topologyKey: true,
      ],
      inputStreamSignature: device.inputStreamSignature,
      inputStreamPhase: .muting
    )
    let snapshots = InMemoryVolumeSnapshotStore(snapshots: [device.uid: snapshot])
    let hardware = MockAudioHardware(devices: [device])
    let restarted = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let interrupted = await restarted.refresh(preserveLogicalMuteOnDeviceChange: false)
    let restored = await restarted.setMuted(false, reason: .toggle)
    let finalSnapshot = await snapshots.snapshot(for: device.uid)

    XCTAssertEqual(interrupted.state, .operationFailed)
    XCTAssertTrue(interrupted.pendingRestoration)
    XCTAssertTrue(interrupted.detail?.contains("hard-mute transaction was interrupted") == true)
    XCTAssertEqual(restored.state, .unmuted)
    XCTAssertTrue(hardware.inputStreamActive[first.id] ?? false)
    XCTAssertTrue(hardware.inputStreamActive[second.id] ?? false)
    XCTAssertNil(finalSnapshot)
  }

  func testRestoreConflictPersistsRestoringPhaseAcrossRestart() async {
    let stream = TestDevice.inputStream(id: 7771)
    let device = TestDevice.verifiedProviderStreams(id: 777, streams: [stream])
    let snapshot = VolumeSnapshot(
      deviceUID: device.uid,
      mechanism: .inputStreamDeactivation,
      channelSignature: device.capabilities.channelSignature,
      reason: .toggle,
      inputStreamStates: [stream.topologyKey: false],
      inputStreamSignature: device.inputStreamSignature,
      inputStreamPhase: .muted
    )
    let snapshots = InMemoryVolumeSnapshotStore(snapshots: [device.uid: snapshot])
    let hardware = MockAudioHardware(devices: [device])
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    // The completed mute was externally bypassed before Unmute. The first
    // restore attempt must leave a durable conflict marker, not discard it.
    let failed = await controller.setMuted(false, reason: .toggle)
    let retained = await snapshots.snapshot(for: device.uid)
    let restarted = MicrophoneController(hardware: hardware, snapshots: snapshots)
    let observed = await restarted.refresh(preserveLogicalMuteOnDeviceChange: false)

    XCTAssertEqual(failed.state, .operationFailed)
    XCTAssertTrue(failed.pendingRestoration)
    XCTAssertEqual(retained?.inputStreamPhase, .restoring)
    XCTAssertEqual(observed.state, .operationFailed)
    XCTAssertTrue(observed.pendingRestoration)
    let retainedAfterRestart = await snapshots.snapshot(for: device.uid)
    XCTAssertNotNil(retainedAfterRestart)
  }

  func testDelayedRollbackReboundRetainsRecoverySnapshot() async {
    let stream = TestDevice.inputStream(id: 7761)
    let device = TestDevice.verifiedProviderStreams(id: 776, streams: [stream])
    let hardware = MockAudioHardware(devices: [device])
    hardware.ignoredInputStreamWriteIDs = [stream.id]
    // Initial read, post-save check, eight failed mute-verification polls,
    // then rollback reads true once and rebounds false during stability.
    hardware.scriptedInputStreamReads[stream.id] =
      [true, true] + Array(repeating: true, count: 8) + [true, false]
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)

    let result = await controller.setMuted(true, reason: .toggle)
    let retained = await snapshots.snapshot(for: device.uid)

    XCTAssertEqual(result.state, .operationFailed)
    XCTAssertFalse(result.state.isVerifiedMuted)
    XCTAssertNotNil(retained)
    XCTAssertEqual(retained?.inputStreamPhase, .restoring)
  }

  func testDefaultDeviceSwitchRestoresOldStreamAndMutesNewDevice() async {
    let firstStream = TestDevice.inputStream(id: 1001)
    let secondStream = TestDevice.inputStream(id: 1101)
    let first = TestDevice.verifiedProviderStreams(id: 10, uid: "first", streams: [firstStream])
    let second = TestDevice.verifiedProviderStreams(id: 11, uid: "second", streams: [secondStream])
    let hardware = MockAudioHardware(devices: [first, second], defaultUID: first.uid)
    let controller = MicrophoneController(
      hardware: hardware, snapshots: InMemoryVolumeSnapshotStore())
    _ = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
    _ = await controller.setMuted(true, reason: .toggle)

    hardware.defaultUID = second.uid
    let switched = await controller.refresh(preserveLogicalMuteOnDeviceChange: true)

    XCTAssertTrue(hardware.inputStreamActive[firstStream.id] ?? false)
    XCTAssertFalse(hardware.inputStreamActive[secondStream.id] ?? true)
    XCTAssertEqual(switched.device?.uid, second.uid)
    XCTAssertEqual(switched.state, .mutedByStreamDeactivation)
  }

  func testDefaultTransitionReconcilesStaleNewDeviceSnapshotBeforeMuting() async {
    let firstStream = TestDevice.inputStream(id: 1001)
    let secondStream = TestDevice.inputStream(id: 1101)
    let first = TestDevice.verifiedProviderStreams(id: 10, uid: "first", streams: [firstStream])
    let second = TestDevice.verifiedProviderStreams(id: 11, uid: "second", streams: [secondStream])
    let hardware = MockAudioHardware(devices: [first, second], defaultUID: first.uid)
    let staleSecond = VolumeSnapshot(
      deviceUID: second.uid,
      mechanism: .inputStreamDeactivation,
      channelSignature: "",
      reason: .toggle,
      inputStreamStates: [secondStream.topologyKey: false],
      inputStreamSignature: second.inputStreamSignature,
      inputStreamPhase: .muted
    )
    let snapshots = InMemoryVolumeSnapshotStore(snapshots: [second.uid: staleSecond])
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)
    _ = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
    _ = await controller.setMuted(true, reason: .toggle)

    hardware.defaultUID = second.uid
    let switched = await controller.refresh(preserveLogicalMuteOnDeviceChange: true)

    XCTAssertEqual(switched.state, .mutedByStreamDeactivation)
    XCTAssertTrue(hardware.inputStreamActive[firstStream.id] ?? false)
    XCTAssertFalse(hardware.inputStreamActive[secondStream.id] ?? true)
    let reconciled = await snapshots.snapshot(for: second.uid)
    XCTAssertEqual(reconciled?.inputStreamStates, [secondStream.topologyKey: true])
  }

  func testDefaultDeviceSwitchReportsPreviousRestoreFailureAndRetainsSnapshot() async {
    let firstStream = TestDevice.inputStream(id: 1001)
    let secondStream = TestDevice.inputStream(id: 1101)
    let first = TestDevice.verifiedProviderStreams(
      id: 10, uid: "first", name: "First Mic", streams: [firstStream])
    let second = TestDevice.verifiedProviderStreams(
      id: 11, uid: "second", name: "Second Mic", streams: [secondStream])
    let hardware = MockAudioHardware(devices: [first, second], defaultUID: first.uid)
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)
    _ = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
    _ = await controller.setMuted(true, reason: .toggle)
    hardware.ignoredInputStreamWriteIDs = [firstStream.id]

    hardware.defaultUID = second.uid
    let switched = await controller.refresh(preserveLogicalMuteOnDeviceChange: true)
    let observedAgain = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)

    XCTAssertEqual(switched.device?.uid, second.uid)
    XCTAssertEqual(switched.state, .mutedByStreamDeactivation)
    XCTAssertTrue(switched.detail?.contains("previous microphone was not fully restored") == true)
    XCTAssertTrue(
      observedAgain.detail?.contains("previous microphone was not fully restored") == true)
    XCTAssertFalse(hardware.inputStreamActive[firstStream.id] ?? true)
    XCTAssertFalse(hardware.inputStreamActive[secondStream.id] ?? true)
    let retained = await snapshots.snapshot(for: first.uid)
    XCTAssertNotNil(retained)
    XCTAssertNotNil(retained?.restorationStartedAt)
  }

  func testDefaultDeviceSwitchRetainsSnapshotWhenPreviousDeviceDisappears() async {
    let firstStream = TestDevice.inputStream(id: 1001)
    let secondStream = TestDevice.inputStream(id: 1101)
    let first = TestDevice.verifiedProviderStreams(
      id: 10, uid: "first", name: "First Mic", streams: [firstStream])
    let second = TestDevice.verifiedProviderStreams(
      id: 11, uid: "second", name: "Second Mic", streams: [secondStream])
    let hardware = MockAudioHardware(devices: [first, second], defaultUID: first.uid)
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(hardware: hardware, snapshots: snapshots)
    _ = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
    _ = await controller.setMuted(true, reason: .toggle)

    hardware.devices = [second]
    hardware.defaultUID = second.uid
    let switched = await controller.refresh(preserveLogicalMuteOnDeviceChange: true)
    let observedAgain = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)

    XCTAssertEqual(switched.device?.uid, second.uid)
    XCTAssertEqual(switched.state, .mutedByStreamDeactivation)
    XCTAssertTrue(switched.detail?.contains("previous microphone is unavailable") == true)
    XCTAssertTrue(observedAgain.detail?.contains("previous microphone is unavailable") == true)
    let retained = await snapshots.snapshot(for: first.uid)
    XCTAssertNotNil(retained)
  }

  func testFollowDefaultKeepsMuteIntentAcrossNoDefaultInterval() async {
    let firstStream = TestDevice.inputStream(id: 1201)
    let secondStream = TestDevice.inputStream(id: 1202)
    let first = TestDevice.verifiedProviderStreams(
      id: 12, uid: "first-default", name: "First Default", streams: [firstStream])
    let second = TestDevice.verifiedProviderStreams(
      id: 13, uid: "second-default", name: "Second Default", streams: [secondStream])
    let hardware = MockAudioHardware(devices: [first, second], defaultUID: first.uid)
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: snapshots,
      controlMode: .followSystemDefault
    )

    _ = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
    let muted = await controller.setMuted(true, reason: .toggle)
    hardware.devices = [second]
    hardware.defaultUID = nil
    let missing = await controller.refresh(preserveLogicalMuteOnDeviceChange: true)
    hardware.defaultUID = second.uid
    let transitioned = await controller.refresh(preserveLogicalMuteOnDeviceChange: true)
    let retainedFirst = await snapshots.snapshot(for: first.uid)
    let retainedSecond = await snapshots.snapshot(for: second.uid)

    XCTAssertEqual(muted.state, .mutedByStreamDeactivation)
    XCTAssertEqual(missing.state, .noInputDevice)
    XCTAssertEqual(transitioned.device?.uid, second.uid)
    XCTAssertEqual(transitioned.state, .mutedByStreamDeactivation)
    XCTAssertFalse(hardware.inputStreamActive[secondStream.id] ?? true)
    XCTAssertNotNil(retainedFirst)
    XCTAssertNotNil(retainedSecond)
  }

  func testDefaultDeviceSwitchWhileUnmutedDoesNotWriteEitherDevice() async {
    let firstStream = TestDevice.inputStream(id: 1001)
    let secondStream = TestDevice.inputStream(id: 1101)
    let first = TestDevice.verifiedProviderStreams(id: 10, uid: "first", streams: [firstStream])
    let second = TestDevice.verifiedProviderStreams(id: 11, uid: "second", streams: [secondStream])
    let hardware = MockAudioHardware(devices: [first, second], defaultUID: first.uid)
    let controller = MicrophoneController(
      hardware: hardware, snapshots: InMemoryVolumeSnapshotStore())
    _ = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)

    hardware.defaultUID = second.uid
    let switched = await controller.refresh(preserveLogicalMuteOnDeviceChange: true)

    XCTAssertEqual(switched.device?.uid, second.uid)
    XCTAssertEqual(switched.state, .unmuted)
    XCTAssertEqual(hardware.inputStreamWriteCount, 0)
    XCTAssertTrue(hardware.inputStreamActive[firstStream.id] ?? false)
    XCTAssertTrue(hardware.inputStreamActive[secondStream.id] ?? false)
  }

  func testPinnedDeviceDoesNotFollowDefaultAndReportsDisconnect() async {
    let pinned = TestDevice.native(id: 20, uid: "pinned")
    let other = TestDevice.native(id: 21, uid: "other")
    let hardware = MockAudioHardware(devices: [pinned, other], defaultUID: other.uid)
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: InMemoryVolumeSnapshotStore(),
      controlMode: .pinned(uid: pinned.uid)
    )

    let connected = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
    hardware.devices.removeAll { $0.uid == pinned.uid }
    let disconnected = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)

    XCTAssertEqual(connected.device?.uid, pinned.uid)
    XCTAssertEqual(disconnected.state, .deviceDisconnected)
    XCTAssertNil(disconnected.device)
  }

  func testPinnedDeviceReconnectRefreshesCapabilitiesWithoutSelectingAnotherDevice() async {
    let pinned = TestDevice.native(id: 20, uid: "pinned")
    let other = TestDevice.native(id: 21, uid: "other")
    let hardware = MockAudioHardware(devices: [pinned, other], defaultUID: other.uid)
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: InMemoryVolumeSnapshotStore(),
      controlMode: .pinned(uid: pinned.uid)
    )
    _ = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
    hardware.devices = [other]
    let disconnected = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)

    let reconnectedStream = TestDevice.inputStream(id: 2201)
    let reconnected = TestDevice.verifiedProviderStreams(
      id: 22,
      uid: pinned.uid,
      name: "Pinned Reconnected",
      streams: [reconnectedStream]
    )
    hardware.devices = [other, reconnected]
    hardware.inputStreamActive[reconnectedStream.id] = true
    let restored = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)

    XCTAssertEqual(disconnected.state, .deviceDisconnected)
    XCTAssertEqual(restored.device?.uid, pinned.uid)
    XCTAssertEqual(restored.device?.name, "Pinned Reconnected")
    XCTAssertEqual(restored.mechanism, .inputStreamDeactivation)
    XCTAssertEqual(restored.state, .unmuted)
    XCTAssertEqual(hardware.nativeWriteCount, 0)
    XCTAssertEqual(hardware.inputStreamWriteCount, 0)
  }

  func testAllInputModeMutesEveryControllableDeviceAndRestoresStreamsAfterRestart() async {
    let firstStream = TestDevice.inputStream(id: 5101)
    let secondStream = TestDevice.inputStream(id: 5201)
    let first = TestDevice.verifiedProviderStreams(
      id: 51, uid: "first-system-input", name: "First Input", streams: [firstStream])
    let second = TestDevice.verifiedProviderStreams(
      id: 52, uid: "second-system-input", name: "Second Input", streams: [secondStream])
    let hardware = MockAudioHardware(devices: [first, second], defaultUID: first.uid)
    let snapshots = InMemoryVolumeSnapshotStore()
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: snapshots,
      controlMode: .allInputDevices
    )

    let muted = await controller.toggleWithIntent()
    let restarted = MicrophoneController(
      hardware: hardware,
      snapshots: snapshots,
      controlMode: .allInputDevices
    )
    let observed = await restarted.refresh(preserveLogicalMuteOnDeviceChange: false)
    let restored = await restarted.toggleWithIntent()
    let finalSnapshots = await snapshots.allSnapshots()

    XCTAssertEqual(muted.intent, .mute)
    XCTAssertEqual(muted.status.state, .mutedByStreamDeactivation)
    XCTAssertEqual(muted.status.mechanism, .allInputDevices)
    XCTAssertEqual(muted.status.device?.uid, MicrophoneController.allInputDevicesUID)
    XCTAssertEqual(hardware.inputStreamWriteCount, 4)
    XCTAssertEqual(observed.state, .mutedByStreamDeactivation)
    XCTAssertTrue(observed.pendingRestoration)
    XCTAssertEqual(restored.intent, .unmute)
    XCTAssertEqual(restored.status.state, .unmuted)
    XCTAssertTrue(hardware.inputStreamActive[firstStream.id] ?? false)
    XCTAssertTrue(hardware.inputStreamActive[secondStream.id] ?? false)
    XCTAssertTrue(finalSnapshots.isEmpty)
  }

  func testAllInputModeReportsUnsupportedInputAndNextToggleUnmutesNativeDevices() async {
    let controllable = TestDevice.nativeOnly(
      id: 61,
      uid: "controllable-system-input",
      name: "Controllable Input"
    )
    let unsupported = TestDevice.unsupported(id: 62, uid: "uncontrolled-system-input")
    let hardware = MockAudioHardware(devices: [controllable, unsupported])
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: InMemoryVolumeSnapshotStore(),
      controlMode: .allInputDevices
    )

    let muted = await controller.toggleWithIntent()
    let nativeAfterMute = hardware.nativeMute[controllable.id] ?? false
    let restored = await controller.toggleWithIntent()

    XCTAssertEqual(muted.intent, .mute)
    XCTAssertEqual(muted.status.state, .operationFailed)
    XCTAssertFalse(muted.status.state.isVerifiedMuted)
    XCTAssertTrue(muted.status.pendingRestoration)
    XCTAssertTrue(muted.status.detail?.contains("cannot control: Unsupported Mic") == true)
    XCTAssertTrue(nativeAfterMute)
    XCTAssertEqual(restored.intent, .unmute)
    XCTAssertEqual(restored.status.state, .unmuted)
    XCTAssertFalse(restored.status.pendingRestoration)
    XCTAssertFalse(hardware.nativeMute[controllable.id] ?? true)
  }

  func testUnsupportedDeviceIsExplicitAndCannotToggle() async {
    let device = TestDevice.unsupported()
    let controller = MicrophoneController(
      hardware: MockAudioHardware(devices: [device]),
      snapshots: InMemoryVolumeSnapshotStore()
    )

    let status = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)

    XCTAssertEqual(status.state, .unsupportedDevice)
    XCTAssertEqual(status.mechanism, .unsupported)
    XCTAssertFalse(status.canToggle)
  }

  func testNarrowingScopeReportsTheInputLeftMutedOutsideIt() async {
    let inScope = TestDevice.nativeOnly(id: 71, uid: "in-scope", name: "In Scope Mic")
    let departing = TestDevice.nativeOnly(id: 72, uid: "departing", name: "Departing Mic")
    let hardware = MockAudioHardware(devices: [inScope, departing], defaultUID: inScope.uid)
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: InMemoryVolumeSnapshotStore(),
      controlMode: .allInputDevices
    )
    _ = await controller.setMuted(true, reason: .toggle)
    XCTAssertTrue(hardware.nativeMute[departing.id] ?? false)

    // Nothing is out of scope while every input is controlled.
    let beforeNarrowing = await controller.outOfScopeMutedDevices()
    XCTAssertTrue(beforeNarrowing.isEmpty)

    await controller.setControlMode(.followSystemDefault)
    let stranded = await controller.outOfScopeMutedDevices()

    XCTAssertEqual(stranded.map(\.uid), [departing.uid])
    // The departing input stays muted: leaving scope must not open a
    // microphone on its own.
    XCTAssertTrue(hardware.nativeMute[departing.id] ?? false)
  }

  func testClearingOutOfScopeMutesRestoresOnlyTheDepartedInput() async {
    let inScope = TestDevice.nativeOnly(id: 73, uid: "in-scope", name: "In Scope Mic")
    let departing = TestDevice.nativeOnly(id: 74, uid: "departing", name: "Departing Mic")
    let hardware = MockAudioHardware(devices: [inScope, departing], defaultUID: inScope.uid)
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: InMemoryVolumeSnapshotStore(),
      controlMode: .allInputDevices
    )
    _ = await controller.setMuted(true, reason: .toggle)
    await controller.setControlMode(.followSystemDefault)

    let failures = await controller.clearOutOfScopeMutes()

    XCTAssertTrue(failures.isEmpty)
    XCTAssertFalse(hardware.nativeMute[departing.id] ?? true)
    // The in-scope device keeps the mute the user actually asked for.
    XCTAssertTrue(hardware.nativeMute[inScope.id] ?? false)
    let remaining = await controller.outOfScopeMutedDevices()
    XCTAssertTrue(remaining.isEmpty)
  }

  func testPinnedScopeReportsEveryOtherMutedInput() async {
    let pinned = TestDevice.nativeOnly(id: 75, uid: "pinned", name: "Pinned Mic")
    let other = TestDevice.nativeOnly(id: 76, uid: "other", name: "Other Mic")
    let hardware = MockAudioHardware(devices: [pinned, other], defaultUID: pinned.uid)
    hardware.nativeMute[other.id] = true
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: InMemoryVolumeSnapshotStore(),
      controlMode: .pinned(uid: pinned.uid)
    )

    let stranded = await controller.outOfScopeMutedDevices()

    XCTAssertEqual(stranded.map(\.uid), [other.uid])
  }

  func testClearingOutOfScopeMutesReportsAnInputItCannotRestore() async {
    let inScope = TestDevice.nativeOnly(id: 77, uid: "in-scope", name: "In Scope Mic")
    let departing = TestDevice.nativeOnly(id: 78, uid: "departing", name: "Departing Mic")
    let hardware = MockAudioHardware(devices: [inScope, departing], defaultUID: inScope.uid)
    hardware.nativeMute[departing.id] = true
    let controller = MicrophoneController(
      hardware: hardware,
      snapshots: InMemoryVolumeSnapshotStore(),
      controlMode: .followSystemDefault
    )
    hardware.ignoreNativeWrites = true

    let failures = await controller.clearOutOfScopeMutes()

    XCTAssertEqual(Array(failures.keys), [departing.name])
    // A refused restore is never reported as success, and the input stays
    // listed so the user can retry.
    let stillListed = await controller.outOfScopeMutedDevices()
    XCTAssertEqual(stillListed.map(\.uid), [departing.uid])
  }
}
