import Foundation

public enum AudioHardwareEvent: Equatable, Sendable {
  case defaultInputChanged
  case devicesChanged
  case deviceStateChanged(uid: String)
}

public protocol AudioHardwareProviding: AnyObject, Sendable {
  func inputDevices() throws -> [AudioDeviceDescriptor]
  func defaultInputDeviceUID() throws -> String?
  func device(uid: String) throws -> AudioDeviceDescriptor?

  func readNativeMute(deviceID: UInt32) throws -> Bool
  func writeNativeMute(_ muted: Bool, deviceID: UInt32) throws
  func readInputStreamActive(streamID: UInt32) throws -> Bool
  func writeInputStreamActive(_ active: Bool, streamID: UInt32) throws
  func readMasterVolume(deviceID: UInt32) throws -> Float
  func writeMasterVolume(_ volume: Float, deviceID: UInt32) throws
  func readVolume(channel: UInt32, deviceID: UInt32) throws -> Float
  func writeVolume(_ volume: Float, channel: UInt32, deviceID: UInt32) throws

  func startObserving(_ handler: @escaping @Sendable (AudioHardwareEvent) -> Void) throws
  func stopObserving()
}

public protocol VolumeSnapshotStoring: Sendable {
  func snapshot(for deviceUID: String) async -> VolumeSnapshot?
  func save(_ snapshot: VolumeSnapshot) async throws
  func remove(deviceUID: String) async throws
  func allSnapshots() async -> [VolumeSnapshot]
}

public actor InMemoryVolumeSnapshotStore: VolumeSnapshotStoring {
  private var snapshots: [String: VolumeSnapshot]

  public init(snapshots: [String: VolumeSnapshot] = [:]) {
    self.snapshots = snapshots
  }

  public func snapshot(for deviceUID: String) -> VolumeSnapshot? { snapshots[deviceUID] }
  public func save(_ snapshot: VolumeSnapshot) throws { snapshots[snapshot.deviceUID] = snapshot }
  public func remove(deviceUID: String) throws { snapshots.removeValue(forKey: deviceUID) }
  public func allSnapshots() -> [VolumeSnapshot] { Array(snapshots.values) }
}

public enum VolumeSnapshotStoreError: Error, LocalizedError, Sendable {
  case persistenceFailed(String)

  public var errorDescription: String? {
    switch self {
    case .persistenceFailed(let detail):
      "MicMute could not persist safe volume-restoration metadata: \(detail)"
    }
  }
}

public actor FileVolumeSnapshotStore: VolumeSnapshotStoring {
  private let fileURL: URL
  private var snapshots: [String: VolumeSnapshot]
  private var loadFailure: String?

  public init(
    fileURL: URL? = nil,
    migrateLegacyUserDefaults: Bool = true,
    legacySnapshotData: Data? = nil
  ) {
    let resolvedURL = fileURL ?? Self.defaultFileURL()
    self.fileURL = resolvedURL
    let migrationData =
      legacySnapshotData
      ?? (migrateLegacyUserDefaults
        ? UserDefaults.standard.data(forKey: "volumeRestorationSnapshots") : nil)
    if FileManager.default.fileExists(atPath: resolvedURL.path) {
      do {
        let data = try Data(contentsOf: resolvedURL)
        snapshots = try JSONDecoder().decode([String: VolumeSnapshot].self, from: data)
        try FileManager.default.setAttributes(
          [.posixPermissions: 0o700],
          ofItemAtPath: resolvedURL.deletingLastPathComponent().path
        )
        try FileManager.default.setAttributes(
          [.posixPermissions: 0o600],
          ofItemAtPath: resolvedURL.path
        )
        loadFailure = nil
      } catch {
        snapshots = [:]
        loadFailure =
          "The existing restoration file at \(resolvedURL.path) is unreadable or invalid. Set the input level manually, then move that file aside before retrying."
      }
    } else if let data = migrationData,
      let decoded = try? JSONDecoder().decode([String: VolumeSnapshot].self, from: data)
    {
      snapshots = decoded
      loadFailure = nil
    } else {
      snapshots = [:]
      loadFailure = nil
    }
  }

  public func snapshot(for deviceUID: String) -> VolumeSnapshot? { snapshots[deviceUID] }

  public func save(_ snapshot: VolumeSnapshot) throws {
    if let loadFailure {
      throw VolumeSnapshotStoreError.persistenceFailed(loadFailure)
    }
    let previous = snapshots.updateValue(snapshot, forKey: snapshot.deviceUID)
    do {
      try persist()
    } catch {
      if let previous {
        snapshots[snapshot.deviceUID] = previous
      } else {
        snapshots.removeValue(forKey: snapshot.deviceUID)
      }
      throw VolumeSnapshotStoreError.persistenceFailed(error.localizedDescription)
    }
  }

  public func remove(deviceUID: String) throws {
    if let loadFailure {
      throw VolumeSnapshotStoreError.persistenceFailed(loadFailure)
    }
    guard let previous = snapshots.removeValue(forKey: deviceUID) else { return }
    do {
      try persist()
    } catch {
      snapshots[deviceUID] = previous
      throw VolumeSnapshotStoreError.persistenceFailed(error.localizedDescription)
    }
  }

  public func allSnapshots() -> [VolumeSnapshot] { Array(snapshots.values) }

  public static func defaultFileURL() -> URL {
    let base =
      FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
      ).first
      ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
        "Library/Application Support", isDirectory: true)
    return
      base
      .appendingPathComponent("MicMute", isDirectory: true)
      .appendingPathComponent("volume-restoration.json", isDirectory: false)
  }

  private func persist() throws {
    try FileManager.default.createDirectory(
      at: fileURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o700],
      ofItemAtPath: fileURL.deletingLastPathComponent().path
    )
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    try encoder.encode(snapshots).write(to: fileURL, options: .atomic)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o600],
      ofItemAtPath: fileURL.path
    )
  }
}
