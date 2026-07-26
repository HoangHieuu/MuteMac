import Foundation

public enum MicrophoneState: String, Codable, CaseIterable, Sendable {
  case unmuted
  case mutedNative
  case mutedByStreamDeactivation
  case mutedByVolumeFallback
  case deviceDisconnected
  case noInputDevice
  case unsupportedDevice
  case permissionRequired
  case operationFailed
  case unknown

  public var isVerifiedMuted: Bool {
    self == .mutedNative || self == .mutedByStreamDeactivation
  }
}

public enum MutingMechanism: String, Codable, CaseIterable, Sendable {
  case nativeMute
  case inputStreamDeactivation
  case masterVolumeFallback
  case perChannelVolumeFallback
  case allInputDevices
  case unsupported
  case unavailable

  public var displayName: String {
    switch self {
    case .nativeMute: "Native mute"
    case .inputStreamDeactivation: "Input streams off"
    case .masterVolumeFallback: "Master-volume fallback"
    case .perChannelVolumeFallback: "Per-channel fallback"
    case .allInputDevices: "All system inputs"
    case .unsupported: "Unsupported"
    case .unavailable: "Unavailable"
    }
  }
}

public enum InputStreamTransactionPhase: String, Codable, Sendable {
  case muting
  case muted
  case restoring
}

public struct AudioInputStreamDescriptor: Identifiable, Codable, Equatable, Sendable {
  public let id: UInt32
  public let startingChannel: UInt32
  public let channelCount: UInt32
  public let terminalType: UInt32
  public let isActive: Bool
  public let isActiveWritable: Bool

  public init(
    id: UInt32,
    startingChannel: UInt32,
    channelCount: UInt32,
    terminalType: UInt32,
    isActive: Bool,
    isActiveWritable: Bool
  ) {
    self.id = id
    self.startingChannel = startingChannel
    self.channelCount = channelCount
    self.terminalType = terminalType
    self.isActive = isActive
    self.isActiveWritable = isActiveWritable
  }

  /// Stable within a persistent device UID even when HAL recycles AudioStreamID values.
  public var topologyKey: String {
    "\(startingChannel):\(channelCount):\(terminalType)"
  }
}

public enum DeviceControlMode: Codable, Equatable, Sendable {
  case allInputDevices
  case followSystemDefault
  case pinned(uid: String)

  private enum CodingKeys: String, CodingKey { case kind, uid }
  private enum Kind: String, Codable { case allInputDevices, followSystemDefault, pinned }

  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    switch try values.decode(Kind.self, forKey: .kind) {
    case .allInputDevices:
      self = .allInputDevices
    case .followSystemDefault:
      self = .followSystemDefault
    case .pinned:
      self = .pinned(uid: try values.decode(String.self, forKey: .uid))
    }
  }

  public func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .allInputDevices:
      try values.encode(Kind.allInputDevices, forKey: .kind)
    case .followSystemDefault:
      try values.encode(Kind.followSystemDefault, forKey: .kind)
    case .pinned(let uid):
      try values.encode(Kind.pinned, forKey: .kind)
      try values.encode(uid, forKey: .uid)
    }
  }

  public var displayName: String {
    switch self {
    case .allInputDevices: "All System Inputs"
    case .followSystemDefault: "Follow System Default"
    case .pinned: "Pinned Microphone"
    }
  }
}

public struct AudioDeviceCapabilities: Codable, Equatable, Sendable {
  public var hasNativeMute: Bool
  public var nativeMuteWritable: Bool
  public var hasMasterVolume: Bool
  public var masterVolumeWritable: Bool
  public var volumeChannels: [UInt32]
  public var writableVolumeChannels: [UInt32]
  /// True only when the hardware provider has independently established that
  /// disabling every input stream is honored by existing cross-process
  /// clients. CoreAudioHardware leaves this false: `sact` is a topology
  /// control, not a general privacy guarantee. The field exists so the
  /// transactional stream code can remain testable and can support a future
  /// provider with an explicit compatibility proof without weakening the
  /// default policy.
  public var streamDeactivationCrossProcessSafe: Bool

  private enum CodingKeys: String, CodingKey {
    case hasNativeMute
    case nativeMuteWritable
    case hasMasterVolume
    case masterVolumeWritable
    case volumeChannels
    case writableVolumeChannels
    case streamDeactivationCrossProcessSafe
  }

  public init(
    hasNativeMute: Bool = false,
    nativeMuteWritable: Bool = false,
    hasMasterVolume: Bool = false,
    masterVolumeWritable: Bool = false,
    volumeChannels: [UInt32] = [],
    writableVolumeChannels: [UInt32] = [],
    streamDeactivationCrossProcessSafe: Bool = false
  ) {
    self.hasNativeMute = hasNativeMute
    self.nativeMuteWritable = nativeMuteWritable
    self.hasMasterVolume = hasMasterVolume
    self.masterVolumeWritable = masterVolumeWritable
    self.volumeChannels = volumeChannels.sorted()
    self.writableVolumeChannels = writableVolumeChannels.sorted()
    self.streamDeactivationCrossProcessSafe = streamDeactivationCrossProcessSafe
  }

  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      hasNativeMute: try values.decodeIfPresent(Bool.self, forKey: .hasNativeMute) ?? false,
      nativeMuteWritable:
        try values.decodeIfPresent(Bool.self, forKey: .nativeMuteWritable) ?? false,
      hasMasterVolume: try values.decodeIfPresent(Bool.self, forKey: .hasMasterVolume) ?? false,
      masterVolumeWritable:
        try values.decodeIfPresent(Bool.self, forKey: .masterVolumeWritable) ?? false,
      volumeChannels: try values.decodeIfPresent([UInt32].self, forKey: .volumeChannels) ?? [],
      writableVolumeChannels:
        try values.decodeIfPresent([UInt32].self, forKey: .writableVolumeChannels) ?? [],
      streamDeactivationCrossProcessSafe:
        try values.decodeIfPresent(Bool.self, forKey: .streamDeactivationCrossProcessSafe) ?? false
    )
  }

  public func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(hasNativeMute, forKey: .hasNativeMute)
    try values.encode(nativeMuteWritable, forKey: .nativeMuteWritable)
    try values.encode(hasMasterVolume, forKey: .hasMasterVolume)
    try values.encode(masterVolumeWritable, forKey: .masterVolumeWritable)
    try values.encode(volumeChannels, forKey: .volumeChannels)
    try values.encode(writableVolumeChannels, forKey: .writableVolumeChannels)
    try values.encode(
      streamDeactivationCrossProcessSafe,
      forKey: .streamDeactivationCrossProcessSafe
    )
  }

  public var preferredMechanism: MutingMechanism {
    if nativeMuteWritable { return .nativeMute }
    if masterVolumeWritable { return .masterVolumeFallback }
    if !writableVolumeChannels.isEmpty { return .perChannelVolumeFallback }
    return .unsupported
  }

  public var channelSignature: String {
    writableVolumeChannels.map(String.init).joined(separator: ",")
  }
}

public struct AudioDeviceDescriptor: Identifiable, Codable, Equatable, Sendable {
  public let id: UInt32
  public let uid: String
  public let name: String
  public let manufacturer: String?
  public let transport: String
  public let inputChannelCount: UInt32
  public let isAlive: Bool
  public let capabilities: AudioDeviceCapabilities
  public let inputStreams: [AudioInputStreamDescriptor]

  public init(
    id: UInt32,
    uid: String,
    name: String,
    manufacturer: String? = nil,
    transport: String = "Unknown",
    inputChannelCount: UInt32,
    isAlive: Bool = true,
    inputStreams: [AudioInputStreamDescriptor] = [],
    capabilities: AudioDeviceCapabilities
  ) {
    self.id = id
    self.uid = uid
    self.name = name
    self.manufacturer = manufacturer
    self.transport = transport
    self.inputChannelCount = inputChannelCount
    self.isAlive = isAlive
    self.capabilities = capabilities
    self.inputStreams = inputStreams.sorted {
      if $0.startingChannel != $1.startingChannel {
        return $0.startingChannel < $1.startingChannel
      }
      if $0.channelCount != $1.channelCount { return $0.channelCount < $1.channelCount }
      if $0.terminalType != $1.terminalType { return $0.terminalType < $1.terminalType }
      return $0.id < $1.id
    }
  }

  public var inputStreamSignature: String {
    inputStreams.map(\.topologyKey).joined(separator: ",")
  }
}

public struct VolumeSnapshot: Codable, Equatable, Sendable {
  public enum Reason: String, Codable, Sendable { case toggle, hold }

  public let deviceUID: String
  public let mechanism: MutingMechanism
  public let masterVolume: Float?
  public let channelVolumes: [UInt32: Float]
  public let channelSignature: String
  public let reason: Reason
  public let createdAt: Date
  public let restorationStartedAt: Date?
  public let inputStreamStates: [String: Bool]?
  public let inputStreamSignature: String?
  public let inputStreamPhase: InputStreamTransactionPhase?

  public init(
    deviceUID: String,
    mechanism: MutingMechanism,
    masterVolume: Float? = nil,
    channelVolumes: [UInt32: Float] = [:],
    channelSignature: String,
    reason: Reason,
    createdAt: Date = Date(),
    restorationStartedAt: Date? = nil,
    inputStreamStates: [String: Bool]? = nil,
    inputStreamSignature: String? = nil,
    inputStreamPhase: InputStreamTransactionPhase? = nil
  ) {
    self.deviceUID = deviceUID
    self.mechanism = mechanism
    self.masterVolume = masterVolume
    self.channelVolumes = channelVolumes
    self.channelSignature = channelSignature
    self.reason = reason
    self.createdAt = createdAt
    self.restorationStartedAt = restorationStartedAt
    self.inputStreamStates = inputStreamStates
    self.inputStreamSignature = inputStreamSignature
    self.inputStreamPhase = inputStreamPhase
  }

  public func markingRestorationStarted(at date: Date = Date()) -> VolumeSnapshot {
    VolumeSnapshot(
      deviceUID: deviceUID,
      mechanism: mechanism,
      masterVolume: masterVolume,
      channelVolumes: channelVolumes,
      channelSignature: channelSignature,
      reason: reason,
      createdAt: createdAt,
      restorationStartedAt: date,
      inputStreamStates: inputStreamStates,
      inputStreamSignature: inputStreamSignature,
      inputStreamPhase: mechanism == .inputStreamDeactivation ? .restoring : inputStreamPhase
    )
  }

  public func markingInputStreamMuteStarted() -> VolumeSnapshot {
    VolumeSnapshot(
      deviceUID: deviceUID,
      mechanism: mechanism,
      masterVolume: masterVolume,
      channelVolumes: channelVolumes,
      channelSignature: channelSignature,
      reason: reason,
      createdAt: createdAt,
      restorationStartedAt: nil,
      inputStreamStates: inputStreamStates,
      inputStreamSignature: inputStreamSignature,
      inputStreamPhase: .muting
    )
  }

  public func markingInputStreamMuteVerified() -> VolumeSnapshot {
    VolumeSnapshot(
      deviceUID: deviceUID,
      mechanism: mechanism,
      masterVolume: masterVolume,
      channelVolumes: channelVolumes,
      channelSignature: channelSignature,
      reason: reason,
      createdAt: createdAt,
      restorationStartedAt: nil,
      inputStreamStates: inputStreamStates,
      inputStreamSignature: inputStreamSignature,
      inputStreamPhase: .muted
    )
  }
}

public struct MicrophoneStatus: Equatable, Sendable {
  public var state: MicrophoneState
  public var device: AudioDeviceDescriptor?
  public var controlMode: DeviceControlMode
  public var mechanism: MutingMechanism
  public var detail: String?
  public var canToggle: Bool
  public var pendingRestoration: Bool
  public var lastVerifiedState: MicrophoneState?
  public var lastVerifiedAt: Date?
  public var operationLatencyMilliseconds: Double?

  public init(
    state: MicrophoneState,
    device: AudioDeviceDescriptor?,
    controlMode: DeviceControlMode,
    mechanism: MutingMechanism,
    detail: String? = nil,
    canToggle: Bool = false,
    pendingRestoration: Bool = false,
    lastVerifiedState: MicrophoneState? = nil,
    lastVerifiedAt: Date? = nil,
    operationLatencyMilliseconds: Double? = nil
  ) {
    self.state = state
    self.device = device
    self.controlMode = controlMode
    self.mechanism = mechanism
    self.detail = detail
    self.canToggle = canToggle
    self.pendingRestoration = pendingRestoration
    self.lastVerifiedState = lastVerifiedState
    self.lastVerifiedAt = lastVerifiedAt
    self.operationLatencyMilliseconds = operationLatencyMilliseconds
  }
}

public enum MicrophoneAction: String, Sendable {
  case toggle
  case holdBegan
  case holdEnded
  case manual
  case deviceTransition
  case recovery
}

public enum MicrophoneTransitionIntent: String, Equatable, Sendable {
  case mute
  case unmute
}

public struct MicrophoneToggleResult: Equatable, Sendable {
  public let status: MicrophoneStatus
  public let intent: MicrophoneTransitionIntent

  public init(status: MicrophoneStatus, intent: MicrophoneTransitionIntent) {
    self.status = status
    self.intent = intent
  }
}

public enum AudioControlError: Error, LocalizedError, Equatable, Sendable {
  case noInputDevice
  case deviceDisconnected(String)
  case unsupportedDevice(String)
  case propertyReadFailed(String)
  case propertyWriteFailed(String)
  case verificationFailed(String)
  case missingRestorationSnapshot(String)
  case unsafeRestoration(String)
  case operationCancelled

  public var errorDescription: String? {
    switch self {
    case .noInputDevice:
      "No input device is available. Connect a microphone and refresh."
    case .deviceDisconnected(let name):
      "\(name) is disconnected. Reconnect that microphone to resume control."
    case .unsupportedDevice(let name):
      "\(name) exposes no writable device-level mute that MicMute can verify across clients. Choose another microphone, use its hardware mute, or select a virtual microphone that supplies silence."
    case .propertyReadFailed(let detail):
      "Core Audio could not read the microphone state: \(detail) Reconnect the device or refresh microphones, then try again."
    case .propertyWriteFailed(let detail):
      "Core Audio could not change the microphone state: \(detail) Check the device connection and try again."
    case .verificationFailed(let detail):
      "The microphone change could not be verified: \(detail) Treat its current state as unknown; check Sound > Input in System Settings before retrying."
    case .missingRestorationSnapshot(let name):
      "MicMute does not have a verified original state for \(name), so it will not guess. Restore that input manually in System Settings or reconnect it, then refresh."
    case .unsafeRestoration(let detail):
      "Saved volume restoration is no longer safe: \(detail) MicMute left the snapshot available; verify the device and set its input level manually if needed."
    case .operationCancelled:
      "The microphone operation was cancelled because the controlled device changed. Verify the newly controlled microphone and retry."
    }
  }
}
