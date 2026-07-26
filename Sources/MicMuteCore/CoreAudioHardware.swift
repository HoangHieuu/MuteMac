@preconcurrency import CoreAudio
import Foundation

public final class CoreAudioHardware: AudioHardwareProviding, @unchecked Sendable {
  private let listenerQueue = DispatchQueue(
    label: "app.micmute.core-audio.listeners", qos: .userInitiated)
  private let lock = NSLock()
  private var listenerBlocks:
    [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

  public init() {}

  deinit {
    stopObserving()
  }

  public func inputDevices() throws -> [AudioDeviceDescriptor] {
    var devices: [AudioDeviceDescriptor] = []
    for id in try allDeviceIDs() {
      // All-input mute must fail closed. Once a device reports input channels,
      // descriptor/control failures must propagate instead of silently omitting it.
      let channels = try inputChannelCount(deviceID: id)
      guard channels > 0 else { continue }
      devices.append(try descriptor(deviceID: id, inputChannels: channels))
    }
    guard devices.allSatisfy({ !$0.uid.isEmpty && !$0.name.isEmpty }) else {
      throw AudioControlError.propertyReadFailed(
        "An input device returned an empty persistent UID or name.")
    }
    let uids = devices.map(\.uid)
    guard Set(uids).count == uids.count else {
      throw AudioControlError.propertyReadFailed(
        "Core Audio returned duplicate persistent input-device UIDs.")
    }
    return devices.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  public func defaultInputDeviceUID() throws -> String? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultInputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var deviceID = kAudioObjectUnknown
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let status = AudioObjectGetPropertyData(
      AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID
    )
    guard status == noErr else {
      throw osStatusError(status, operation: "read default input device")
    }
    guard deviceID != kAudioObjectUnknown else { return nil }
    return try stringProperty(kAudioDevicePropertyDeviceUID, objectID: deviceID)
  }

  public func device(uid: String) throws -> AudioDeviceDescriptor? {
    try inputDevices().first { $0.uid == uid }
  }

  public func readNativeMute(deviceID: UInt32) throws -> Bool {
    try readUInt32(
      selector: kAudioDevicePropertyMute,
      objectID: deviceID,
      scope: kAudioDevicePropertyScopeInput,
      element: kAudioObjectPropertyElementMain
    ) != 0
  }

  public func writeNativeMute(_ muted: Bool, deviceID: UInt32) throws {
    try writeUInt32(
      muted ? 1 : 0,
      selector: kAudioDevicePropertyMute,
      objectID: deviceID,
      scope: kAudioDevicePropertyScopeInput,
      element: kAudioObjectPropertyElementMain
    )
  }

  public func readInputStreamActive(streamID: UInt32) throws -> Bool {
    try readUInt32(
      selector: kAudioStreamPropertyIsActive,
      objectID: streamID,
      scope: kAudioObjectPropertyScopeGlobal,
      element: kAudioObjectPropertyElementMain
    ) != 0
  }

  public func writeInputStreamActive(_ active: Bool, streamID: UInt32) throws {
    try writeUInt32(
      active ? 1 : 0,
      selector: kAudioStreamPropertyIsActive,
      objectID: streamID,
      scope: kAudioObjectPropertyScopeGlobal,
      element: kAudioObjectPropertyElementMain
    )
  }

  public func readMasterVolume(deviceID: UInt32) throws -> Float {
    try readFloat(
      selector: kAudioDevicePropertyVolumeScalar,
      objectID: deviceID,
      scope: kAudioDevicePropertyScopeInput,
      element: kAudioObjectPropertyElementMain
    )
  }

  public func writeMasterVolume(_ volume: Float, deviceID: UInt32) throws {
    try writeFloat(
      volume,
      selector: kAudioDevicePropertyVolumeScalar,
      objectID: deviceID,
      scope: kAudioDevicePropertyScopeInput,
      element: kAudioObjectPropertyElementMain
    )
  }

  public func readVolume(channel: UInt32, deviceID: UInt32) throws -> Float {
    try readFloat(
      selector: kAudioDevicePropertyVolumeScalar,
      objectID: deviceID,
      scope: kAudioDevicePropertyScopeInput,
      element: channel
    )
  }

  public func writeVolume(_ volume: Float, channel: UInt32, deviceID: UInt32) throws {
    try writeFloat(
      volume,
      selector: kAudioDevicePropertyVolumeScalar,
      objectID: deviceID,
      scope: kAudioDevicePropertyScopeInput,
      element: channel
    )
  }

  public func startObserving(_ handler: @escaping @Sendable (AudioHardwareEvent) -> Void) throws {
    stopObserving()
    do {
      try addListener(
        objectID: AudioObjectID(kAudioObjectSystemObject),
        address: AudioObjectPropertyAddress(
          mSelector: kAudioHardwarePropertyDefaultInputDevice,
          mScope: kAudioObjectPropertyScopeGlobal,
          mElement: kAudioObjectPropertyElementMain
        )
      ) { handler(.defaultInputChanged) }
      try addListener(
        objectID: AudioObjectID(kAudioObjectSystemObject),
        address: AudioObjectPropertyAddress(
          mSelector: kAudioHardwarePropertyDevices,
          mScope: kAudioObjectPropertyScopeGlobal,
          mElement: kAudioObjectPropertyElementMain
        )
      ) { handler(.devicesChanged) }
      let serviceRestartedAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyServiceRestarted,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
      )
      if hasProperty(
        serviceRestartedAddress,
        objectID: AudioObjectID(kAudioObjectSystemObject)
      ) {
        try addListener(
          objectID: AudioObjectID(kAudioObjectSystemObject),
          address: serviceRestartedAddress
        ) { handler(.devicesChanged) }
      }

      for device in try inputDevices() {
        for (selector, scope) in [
          (kAudioDevicePropertyStreams, kAudioDevicePropertyScopeInput),
          (kAudioDevicePropertyStreamConfiguration, kAudioDevicePropertyScopeInput),
          (kAudioDevicePropertyDeviceHasChanged, kAudioObjectPropertyScopeGlobal),
        ] {
          let address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
          )
          guard hasProperty(address, objectID: device.id) else { continue }
          try addListener(objectID: device.id, address: address) {
            handler(.devicesChanged)
          }
        }
        for selector in [
          kAudioDevicePropertyMute, kAudioDevicePropertyVolumeScalar,
          kAudioDevicePropertyDeviceIsAlive,
        ] {
          let scope: AudioObjectPropertyScope =
            selector == kAudioDevicePropertyDeviceIsAlive
            ? kAudioObjectPropertyScopeGlobal
            : kAudioDevicePropertyScopeInput
          let address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
          )
          guard hasProperty(address, objectID: device.id) else { continue }
          try addListener(objectID: device.id, address: address) {
            handler(.deviceStateChanged(uid: device.uid))
          }
        }
        for channel in device.capabilities.volumeChannels {
          let address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: channel
          )
          try addListener(objectID: device.id, address: address) {
            handler(.deviceStateChanged(uid: device.uid))
          }
        }
        for stream in device.inputStreams {
          let address = AudioObjectPropertyAddress(
            mSelector: kAudioStreamPropertyIsActive,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
          )
          guard hasProperty(address, objectID: stream.id) else { continue }
          try addListener(objectID: stream.id, address: address) {
            handler(.deviceStateChanged(uid: device.uid))
          }
        }
      }
    } catch {
      stopObserving()
      throw error
    }
  }

  public func stopObserving() {
    lock.lock()
    let current = listenerBlocks
    listenerBlocks.removeAll()
    lock.unlock()
    for (objectID, var address, block) in current {
      AudioObjectRemovePropertyListenerBlock(objectID, &address, listenerQueue, block)
    }
  }

  private func descriptor(deviceID: AudioDeviceID, inputChannels: UInt32) throws
    -> AudioDeviceDescriptor
  {
    let uid = try stringProperty(kAudioDevicePropertyDeviceUID, objectID: deviceID)
    let name = try stringProperty(kAudioObjectPropertyName, objectID: deviceID)
    let manufacturer = try? stringProperty(kAudioObjectPropertyManufacturer, objectID: deviceID)
    let alive =
      ((try? readUInt32(
        selector: kAudioDevicePropertyDeviceIsAlive,
        objectID: deviceID,
        scope: kAudioObjectPropertyScopeGlobal,
        element: kAudioObjectPropertyElementMain
      )) ?? 1) != 0
    let capabilities = capabilities(deviceID: deviceID, inputChannels: inputChannels)
    let streams = try inputStreams(deviceID: deviceID)
    guard !streams.isEmpty else {
      throw AudioControlError.propertyReadFailed(
        "\(name) reports input channels but exposes no input AudioStream objects.")
    }
    let topologyKeys = streams.map(\.topologyKey)
    guard Set(topologyKeys).count == topologyKeys.count else {
      throw AudioControlError.propertyReadFailed(
        "\(name) exposes ambiguous input-stream topology identifiers.")
    }
    return AudioDeviceDescriptor(
      id: deviceID,
      uid: uid,
      name: name,
      manufacturer: manufacturer,
      transport: transportName(deviceID: deviceID),
      inputChannelCount: inputChannels,
      isAlive: alive,
      inputStreams: streams,
      capabilities: capabilities
    )
  }

  private func inputStreams(deviceID: AudioDeviceID) throws -> [AudioInputStreamDescriptor] {
    let streamIDs: [AudioStreamID] = try stableObjectIDList(
      selector: kAudioDevicePropertyStreams,
      objectID: deviceID,
      scope: kAudioDevicePropertyScopeInput,
      element: kAudioObjectPropertyElementMain,
      operation: "read input stream list"
    )

    return try streamIDs.map { streamID in
      let direction = try readUInt32(
        selector: kAudioStreamPropertyDirection,
        objectID: streamID,
        scope: kAudioObjectPropertyScopeGlobal,
        element: kAudioObjectPropertyElementMain
      )
      guard direction == 1 else {
        throw AudioControlError.propertyReadFailed(
          "Core Audio returned a non-input stream from the input-scoped stream list.")
      }
      let activeAddress = self.address(
        selector: kAudioStreamPropertyIsActive,
        scope: kAudioObjectPropertyScopeGlobal,
        element: kAudioObjectPropertyElementMain
      )
      let format = try readStreamFormat(streamID: streamID)
      return AudioInputStreamDescriptor(
        id: streamID,
        startingChannel: try readUInt32(
          selector: kAudioStreamPropertyStartingChannel,
          objectID: streamID,
          scope: kAudioObjectPropertyScopeGlobal,
          element: kAudioObjectPropertyElementMain
        ),
        channelCount: format.mChannelsPerFrame,
        terminalType: try readUInt32(
          selector: kAudioStreamPropertyTerminalType,
          objectID: streamID,
          scope: kAudioObjectPropertyScopeGlobal,
          element: kAudioObjectPropertyElementMain
        ),
        isActive: try readInputStreamActive(streamID: streamID),
        isActiveWritable: isSettable(activeAddress, objectID: streamID)
      )
    }.sorted {
      if $0.startingChannel != $1.startingChannel {
        return $0.startingChannel < $1.startingChannel
      }
      return $0.id < $1.id
    }
  }

  private func readStreamFormat(streamID: AudioStreamID) throws -> AudioStreamBasicDescription {
    var address = self.address(
      selector: kAudioStreamPropertyVirtualFormat,
      scope: kAudioObjectPropertyScopeGlobal,
      element: kAudioObjectPropertyElementMain
    )
    var value = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    let status = AudioObjectGetPropertyData(streamID, &address, 0, nil, &size, &value)
    guard status == noErr else {
      throw osStatusError(status, operation: "read input stream format")
    }
    guard value.mChannelsPerFrame > 0 else {
      throw AudioControlError.propertyReadFailed(
        "An input stream reported an empty channel layout.")
    }
    return value
  }

  private func capabilities(deviceID: AudioDeviceID, inputChannels: UInt32)
    -> AudioDeviceCapabilities
  {
    let native = address(
      selector: kAudioDevicePropertyMute,
      scope: kAudioDevicePropertyScopeInput,
      element: kAudioObjectPropertyElementMain
    )
    let master = address(
      selector: kAudioDevicePropertyVolumeScalar,
      scope: kAudioDevicePropertyScopeInput,
      element: kAudioObjectPropertyElementMain
    )
    var presentChannels: [UInt32] = []
    var writableChannels: [UInt32] = []
    if inputChannels > 0 {
      for channel in 1...inputChannels {
        let channelAddress = address(
          selector: kAudioDevicePropertyVolumeScalar,
          scope: kAudioDevicePropertyScopeInput,
          element: channel
        )
        if hasProperty(channelAddress, objectID: deviceID) {
          presentChannels.append(channel)
          if isSettable(channelAddress, objectID: deviceID) { writableChannels.append(channel) }
        }
      }
    }
    return AudioDeviceCapabilities(
      hasNativeMute: hasProperty(native, objectID: deviceID),
      nativeMuteWritable: isSettable(native, objectID: deviceID),
      hasMasterVolume: hasProperty(master, objectID: deviceID),
      masterVolumeWritable: isSettable(master, objectID: deviceID),
      volumeChannels: presentChannels,
      writableVolumeChannels: writableChannels
    )
  }

  private func allDeviceIDs() throws -> [AudioDeviceID] {
    try stableObjectIDList(
      selector: kAudioHardwarePropertyDevices,
      objectID: AudioObjectID(kAudioObjectSystemObject),
      scope: kAudioObjectPropertyScopeGlobal,
      element: kAudioObjectPropertyElementMain,
      operation: "read device list"
    )
  }

  private func stableObjectIDList(
    selector: AudioObjectPropertySelector,
    objectID: AudioObjectID,
    scope: AudioObjectPropertyScope,
    element: AudioObjectPropertyElement,
    operation: String
  ) throws -> [AudioObjectID] {
    let stride = MemoryLayout<AudioObjectID>.stride
    var previous: [AudioObjectID]?
    var lastStatus: OSStatus?

    for _ in 0..<4 {
      var address = self.address(selector: selector, scope: scope, element: element)
      var size: UInt32 = 0
      let sizeStatus = AudioObjectGetPropertyDataSize(objectID, &address, 0, nil, &size)
      guard sizeStatus == noErr else {
        lastStatus = sizeStatus
        continue
      }
      guard Int(size) % stride == 0 else {
        throw AudioControlError.propertyReadFailed(
          "\(operation) returned a non-integral AudioObjectID buffer.")
      }

      let count = Int(size) / stride
      var values = [AudioObjectID](repeating: 0, count: count)
      if count > 0 {
        var readSize = size
        let readStatus = AudioObjectGetPropertyData(
          objectID, &address, 0, nil, &readSize, &values
        )
        guard readStatus == noErr else {
          lastStatus = readStatus
          continue
        }
        guard readSize == size, Int(readSize) % stride == 0 else {
          previous = nil
          continue
        }
      }

      // Require two consecutive identical snapshots. A device/stream list can
      // change between Core Audio's size query and data read; accepting only a
      // stable set prevents a truncated list from becoming a false hard mute.
      values.sort()
      if previous == values { return values }
      previous = values
    }

    if let lastStatus {
      throw osStatusError(lastStatus, operation: operation)
    }
    throw AudioControlError.propertyReadFailed(
      "\(operation) kept changing during bounded enumeration.")
  }

  private func inputChannelCount(deviceID: AudioDeviceID) throws -> UInt32 {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyStreamConfiguration,
      mScope: kAudioDevicePropertyScopeInput,
      mElement: kAudioObjectPropertyElementMain
    )
    var size: UInt32 = 0
    var status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size)
    guard status == noErr else {
      throw osStatusError(status, operation: "read input channel layout")
    }
    let raw = UnsafeMutableRawPointer.allocate(
      byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { raw.deallocate() }
    status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, raw)
    guard status == noErr else {
      throw osStatusError(status, operation: "read input channel layout")
    }
    let list = UnsafeMutableAudioBufferListPointer(
      raw.assumingMemoryBound(to: AudioBufferList.self))
    return list.reduce(0) { $0 + $1.mNumberChannels }
  }

  private func stringProperty(_ selector: AudioObjectPropertySelector, objectID: AudioObjectID)
    throws -> String
  {
    var address = self.address(
      selector: selector,
      scope: kAudioObjectPropertyScopeGlobal,
      element: kAudioObjectPropertyElementMain
    )
    var value: CFString = "" as CFString
    var size = UInt32(MemoryLayout<CFString>.size)
    let status = withUnsafeMutablePointer(to: &value) {
      AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, $0)
    }
    guard status == noErr else { throw osStatusError(status, operation: "read string property") }
    return value as String
  }

  private func readUInt32(
    selector: AudioObjectPropertySelector,
    objectID: AudioObjectID,
    scope: AudioObjectPropertyScope,
    element: AudioObjectPropertyElement
  ) throws -> UInt32 {
    var address = self.address(selector: selector, scope: scope, element: element)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value)
    guard status == noErr else { throw osStatusError(status, operation: "read UInt32 property") }
    return value
  }

  private func writeUInt32(
    _ value: UInt32,
    selector: AudioObjectPropertySelector,
    objectID: AudioObjectID,
    scope: AudioObjectPropertyScope,
    element: AudioObjectPropertyElement
  ) throws {
    var address = self.address(selector: selector, scope: scope, element: element)
    var mutableValue = value
    let size = UInt32(MemoryLayout<UInt32>.size)
    let status = AudioObjectSetPropertyData(objectID, &address, 0, nil, size, &mutableValue)
    guard status == noErr else {
      throw AudioControlError.propertyWriteFailed(
        "write UInt32 property failed (\(fourCharacterCode(status)), \(status))")
    }
  }

  private func readFloat(
    selector: AudioObjectPropertySelector,
    objectID: AudioObjectID,
    scope: AudioObjectPropertyScope,
    element: AudioObjectPropertyElement
  ) throws -> Float {
    var address = self.address(selector: selector, scope: scope, element: element)
    var value: Float32 = 0
    var size = UInt32(MemoryLayout<Float32>.size)
    let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value)
    guard status == noErr else { throw osStatusError(status, operation: "read volume property") }
    return value
  }

  private func writeFloat(
    _ value: Float,
    selector: AudioObjectPropertySelector,
    objectID: AudioObjectID,
    scope: AudioObjectPropertyScope,
    element: AudioObjectPropertyElement
  ) throws {
    var address = self.address(selector: selector, scope: scope, element: element)
    var mutableValue = Float32(value)
    let size = UInt32(MemoryLayout<Float32>.size)
    let status = AudioObjectSetPropertyData(objectID, &address, 0, nil, size, &mutableValue)
    guard status == noErr else {
      throw AudioControlError.propertyWriteFailed(
        "write volume property failed (\(fourCharacterCode(status)), \(status))")
    }
  }

  private func address(
    selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope,
    element: AudioObjectPropertyElement
  ) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
  }

  private func hasProperty(_ original: AudioObjectPropertyAddress, objectID: AudioObjectID) -> Bool
  {
    var address = original
    return AudioObjectHasProperty(objectID, &address)
  }

  private func isSettable(_ original: AudioObjectPropertyAddress, objectID: AudioObjectID) -> Bool {
    guard hasProperty(original, objectID: objectID) else { return false }
    var address = original
    var settable: DarwinBoolean = false
    return AudioObjectIsPropertySettable(objectID, &address, &settable) == noErr
      && settable.boolValue
  }

  private func transportName(deviceID: AudioDeviceID) -> String {
    guard
      let raw = try? readUInt32(
        selector: kAudioDevicePropertyTransportType,
        objectID: deviceID,
        scope: kAudioObjectPropertyScopeGlobal,
        element: kAudioObjectPropertyElementMain
      )
    else { return "Unknown" }
    switch raw {
    case kAudioDeviceTransportTypeBuiltIn: return "Built-in"
    case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
      return "Bluetooth"
    case kAudioDeviceTransportTypeUSB: return "USB"
    case kAudioDeviceTransportTypeVirtual: return "Virtual"
    case kAudioDeviceTransportTypeAggregate: return "Aggregate"
    case kAudioDeviceTransportTypeContinuityCaptureWired:
      return "Continuity Capture (wired)"
    case kAudioDeviceTransportTypeContinuityCaptureWireless:
      return "Continuity Capture (wireless)"
    case kAudioDeviceTransportTypePCI: return "PCI"
    default: return "Other"
    }
  }

  private func addListener(
    objectID: AudioObjectID,
    address original: AudioObjectPropertyAddress,
    handler: @escaping @Sendable () -> Void
  ) throws {
    var address = original
    let block: AudioObjectPropertyListenerBlock = { _, _ in handler() }
    let status = AudioObjectAddPropertyListenerBlock(objectID, &address, listenerQueue, block)
    guard status == noErr else {
      throw osStatusError(status, operation: "register property listener")
    }
    lock.lock()
    listenerBlocks.append((objectID, original, block))
    lock.unlock()
  }

  private func osStatusError(_ status: OSStatus, operation: String) -> AudioControlError {
    let code = fourCharacterCode(status)
    return .propertyReadFailed("\(operation) failed (\(code), \(status))")
  }

  private func fourCharacterCode(_ status: OSStatus) -> String {
    let value = UInt32(bitPattern: status)
    let bytes = [24, 16, 8, 0].map { UInt8((value >> UInt32($0)) & 0xff) }
    if bytes.allSatisfy({ $0 >= 32 && $0 <= 126 }) {
      return "'" + String(bytes: bytes, encoding: .ascii)! + "'"
    }
    return "OSStatus"
  }
}
