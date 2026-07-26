import Foundation

@testable import MicMuteCore

final class MockAudioHardware: AudioHardwareProviding, @unchecked Sendable {
  var devices: [AudioDeviceDescriptor]
  var defaultUID: String?
  var nativeMute: [UInt32: Bool] = [:]
  var masterVolume: [UInt32: Float] = [:]
  var channelVolume: [UInt32: [UInt32: Float]] = [:]
  var inputStreamActive: [UInt32: Bool] = [:]
  var scriptedInputStreamReads: [UInt32: [Bool]] = [:]
  var nativeWriteCount = 0
  var masterWriteCount = 0
  var channelWriteCount = 0
  var inputStreamReadCount = 0
  var inputStreamReadCounts: [UInt32: Int] = [:]
  var inputStreamWriteCount = 0
  var inputStreamWriteCounts: [UInt32: Int] = [:]
  var ignoreNativeWrites = false
  var ignoreMasterWrites = false
  var ignoreChannelWrites = false
  var ignoreInputStreamWrites = false
  var ignoredInputStreamWriteIDs: Set<UInt32> = []
  var failedInputStreamWriteIDs: Set<UInt32> = []
  var inputStreamWriteFailuresRemaining: [UInt32: Int] = [:]
  var ignoreMasterRestoreWrites = false
  var failChannelMuteChannels: Set<UInt32> = []
  var failChannelRestoreChannels: Set<UInt32> = []
  var throwOnWrite = false
  var observationHandler: (@Sendable (AudioHardwareEvent) -> Void)?

  init(devices: [AudioDeviceDescriptor], defaultUID: String? = nil) {
    self.devices = devices
    self.defaultUID = defaultUID ?? devices.first?.uid
    for stream in devices.flatMap(\.inputStreams) {
      inputStreamActive[stream.id] = stream.isActive
    }
  }

  func inputDevices() throws -> [AudioDeviceDescriptor] { devices }
  func defaultInputDeviceUID() throws -> String? { defaultUID }
  func device(uid: String) throws -> AudioDeviceDescriptor? { devices.first { $0.uid == uid } }

  func readNativeMute(deviceID: UInt32) throws -> Bool { nativeMute[deviceID] ?? false }
  func writeNativeMute(_ muted: Bool, deviceID: UInt32) throws {
    if throwOnWrite { throw AudioControlError.propertyWriteFailed("simulated") }
    nativeWriteCount += 1
    if !ignoreNativeWrites { nativeMute[deviceID] = muted }
  }

  func readMasterVolume(deviceID: UInt32) throws -> Float { masterVolume[deviceID] ?? 0.75 }
  func writeMasterVolume(_ volume: Float, deviceID: UInt32) throws {
    if throwOnWrite { throw AudioControlError.propertyWriteFailed("simulated") }
    masterWriteCount += 1
    if !ignoreMasterWrites && !(ignoreMasterRestoreWrites && volume > 0) {
      masterVolume[deviceID] = volume
    }
  }

  func readVolume(channel: UInt32, deviceID: UInt32) throws -> Float {
    channelVolume[deviceID]?[channel] ?? 0.75
  }
  func writeVolume(_ volume: Float, channel: UInt32, deviceID: UInt32) throws {
    if throwOnWrite { throw AudioControlError.propertyWriteFailed("simulated") }
    if volume <= MicrophoneController.zeroTolerance, failChannelMuteChannels.contains(channel) {
      throw AudioControlError.propertyWriteFailed("simulated channel mute")
    }
    if volume > 0, failChannelRestoreChannels.contains(channel) {
      throw AudioControlError.propertyWriteFailed("simulated channel restore")
    }
    channelWriteCount += 1
    if !ignoreChannelWrites { channelVolume[deviceID, default: [:]][channel] = volume }
  }

  func readInputStreamActive(streamID: UInt32) throws -> Bool {
    inputStreamReadCount += 1
    inputStreamReadCounts[streamID, default: 0] += 1
    if var scripted = scriptedInputStreamReads[streamID], !scripted.isEmpty {
      let value = scripted.removeFirst()
      scriptedInputStreamReads[streamID] = scripted
      inputStreamActive[streamID] = value
      return value
    }
    return inputStreamActive[streamID] ?? false
  }

  func writeInputStreamActive(_ active: Bool, streamID: UInt32) throws {
    if let remaining = inputStreamWriteFailuresRemaining[streamID], remaining > 0 {
      inputStreamWriteFailuresRemaining[streamID] = remaining - 1
      throw AudioControlError.propertyWriteFailed("simulated input-stream write")
    }
    if throwOnWrite || failedInputStreamWriteIDs.contains(streamID) {
      throw AudioControlError.propertyWriteFailed("simulated input-stream write")
    }
    inputStreamWriteCount += 1
    inputStreamWriteCounts[streamID, default: 0] += 1
    if !ignoreInputStreamWrites, !ignoredInputStreamWriteIDs.contains(streamID) {
      inputStreamActive[streamID] = active
    }
  }

  func startObserving(_ handler: @escaping @Sendable (AudioHardwareEvent) -> Void) throws {
    observationHandler = handler
  }
  func stopObserving() { observationHandler = nil }
}

enum TestDevice {
  static func inputStream(
    id: UInt32,
    startingChannel: UInt32 = 1,
    channelCount: UInt32 = 1,
    terminalType: UInt32 = 0,
    isActive: Bool = true,
    isActiveWritable: Bool = true
  ) -> AudioInputStreamDescriptor {
    AudioInputStreamDescriptor(
      id: id,
      startingChannel: startingChannel,
      channelCount: channelCount,
      terminalType: terminalType,
      isActive: isActive,
      isActiveWritable: isActiveWritable
    )
  }

  static func native(
    id: UInt32 = 1,
    uid: String = "native",
    name: String = "Native Mic",
    inputStreams: [AudioInputStreamDescriptor] = []
  ) -> AudioDeviceDescriptor {
    AudioDeviceDescriptor(
      id: id,
      uid: uid,
      name: name,
      inputChannelCount: 1,
      inputStreams: inputStreams,
      capabilities: AudioDeviceCapabilities(
        hasNativeMute: true,
        nativeMuteWritable: true,
        hasMasterVolume: true,
        masterVolumeWritable: true
      )
    )
  }

  static func nativeOnly(
    id: UInt32 = 5,
    uid: String = "native-only",
    name: String = "Native-only Mic",
    inputStreams: [AudioInputStreamDescriptor] = []
  ) -> AudioDeviceDescriptor {
    AudioDeviceDescriptor(
      id: id,
      uid: uid,
      name: name,
      inputChannelCount: 1,
      inputStreams: inputStreams,
      capabilities: AudioDeviceCapabilities(
        hasNativeMute: true,
        nativeMuteWritable: true
      )
    )
  }

  static func master(id: UInt32 = 2, uid: String = "master", name: String = "Master Mic")
    -> AudioDeviceDescriptor
  {
    AudioDeviceDescriptor(
      id: id,
      uid: uid,
      name: name,
      inputChannelCount: 1,
      capabilities: AudioDeviceCapabilities(
        hasMasterVolume: true,
        masterVolumeWritable: true
      )
    )
  }

  static func verifiedProviderStreams(
    id: UInt32 = 6,
    uid: String = "streams",
    name: String = "Stream Mic",
    transport: String = "Unknown",
    streams: [AudioInputStreamDescriptor]? = nil
  ) -> AudioDeviceDescriptor {
    let resolvedStreams =
      streams
      ?? [
        inputStream(
          id: id * 100,
          startingChannel: 1
        )
      ]
    return AudioDeviceDescriptor(
      id: id,
      uid: uid,
      name: name,
      transport: transport,
      inputChannelCount: resolvedStreams.reduce(0) { $0 + $1.channelCount },
      inputStreams: resolvedStreams,
      // This fixture models a provider with an explicit cross-process
      // compatibility proof so the legacy transactional stream tests remain
      // meaningful. CoreAudioHardware leaves the capability false.
      capabilities: AudioDeviceCapabilities(
        streamDeactivationCrossProcessSafe: true
      )
    )
  }

  static func channels(
    id: UInt32 = 3,
    uid: String = "channels",
    name: String = "Channel Mic",
    channels: [UInt32] = [1, 2]
  ) -> AudioDeviceDescriptor {
    AudioDeviceDescriptor(
      id: id,
      uid: uid,
      name: name,
      inputChannelCount: UInt32(channels.count),
      capabilities: AudioDeviceCapabilities(
        volumeChannels: channels,
        writableVolumeChannels: channels
      )
    )
  }

  static func unsupported(id: UInt32 = 4, uid: String = "unsupported") -> AudioDeviceDescriptor {
    AudioDeviceDescriptor(
      id: id,
      uid: uid,
      name: "Unsupported Mic",
      inputChannelCount: 1,
      capabilities: AudioDeviceCapabilities()
    )
  }
}
