import Foundation

public actor MicrophoneController {
  public static let zeroTolerance: Float = 0.0001
  public static let verificationTolerance: Float = 0.002
  public static let allInputDevicesUID = "app.micmute.all-input-devices"
  private static let inputStreamPollAttempts = 8
  private static let inputStreamPollInterval: Duration = .milliseconds(5)

  private let hardware: any AudioHardwareProviding
  private let snapshots: any VolumeSnapshotStoring
  private var controlMode: DeviceControlMode
  private var lastControlledUID: String?
  private var logicalMuted = false
  private var pendingRestorationUIDs: Set<String> = []
  private var pendingRecoveryWarnings: [String: String] = [:]
  private var lastVerifiedStates: [String: MicrophoneState] = [:]
  private var lastVerifiedDates: [String: Date] = [:]
  private var logicalTransactionActive = false
  private var logicalTransactionWaiters: [CheckedContinuation<Void, Never>] = []

  public init(
    hardware: any AudioHardwareProviding,
    snapshots: any VolumeSnapshotStoring,
    controlMode: DeviceControlMode = .followSystemDefault
  ) {
    self.hardware = hardware
    self.snapshots = snapshots
    self.controlMode = controlMode
  }

  public func setControlMode(_ mode: DeviceControlMode) async {
    await acquireLogicalTransaction()
    defer { releaseLogicalTransaction() }
    controlMode = mode
  }

  public func currentControlMode() -> DeviceControlMode { controlMode }
  public func isLogicallyMuted() -> Bool { logicalMuted }

  public func availableDevices() throws -> [AudioDeviceDescriptor] {
    try hardware.inputDevices()
  }

  public func refresh(preserveLogicalMuteOnDeviceChange: Bool = true) async -> MicrophoneStatus {
    await acquireLogicalTransaction()
    defer { releaseLogicalTransaction() }
    return await refreshWithoutTransaction(
      preserveLogicalMuteOnDeviceChange: preserveLogicalMuteOnDeviceChange)
  }

  private func refreshWithoutTransaction(
    preserveLogicalMuteOnDeviceChange: Bool
  ) async -> MicrophoneStatus {
    if controlMode == .allInputDevices {
      return await refreshAllInputDevices()
    }
    do {
      let target = try resolveDevice()
      guard let device = target else {
        // Keep the selected UID and logical mute intent across a brief
        // no-default interval. Otherwise a muted default that disconnects
        // just before the replacement appears would silently clear the
        // intent and leave the replacement microphone live.
        let savedSnapshots = await snapshots.allSnapshots()
        let hasDurableMuteIntent = logicalMuted || !savedSnapshots.isEmpty
        if !hasDurableMuteIntent {
          lastControlledUID = nil
          logicalMuted = false
        } else {
          logicalMuted = true
        }
        return statusForMissingDevice()
      }

      if let previousUID = lastControlledUID,
        previousUID != device.uid,
        logicalMuted,
        preserveLogicalMuteOnDeviceChange
      {
        // A snapshot on the newly selected device may be stale from a prior
        // selection. Treat its current state as authoritative while
        // reconciling this explicit device transition; the subsequent mute
        // transaction captures the exact state for the new session.
        let observed = try await readStatus(
          device: device,
          reapplyCompletedMute: false
        )
        _ = recordVerified(observed)
        let restorationWarning = await restorePreviousDeviceIfAppropriate(uid: previousUID)
        lastControlledUID = device.uid
        var transitioned = await setMutedWithoutTransaction(
          true, reason: .toggle, deviceOverride: device)
        if let restorationWarning {
          let prefix = transitioned.detail.map { $0 + " " } ?? ""
          transitioned.detail = prefix + restorationWarning
        }
        return transitioned
      }

      lastControlledUID = device.uid
      let status = recordVerified(try await readStatus(device: device))
      if status.state != .operationFailed && status.state != .unknown {
        logicalMuted = status.state.isVerifiedMuted
      }
      return status
    } catch let error as AudioControlError {
      return failureStatus(error)
    } catch {
      return failureStatus(.propertyReadFailed(error.localizedDescription))
    }
  }

  public func toggle(reason: VolumeSnapshot.Reason = .toggle) async -> MicrophoneStatus {
    await acquireLogicalTransaction()
    defer { releaseLogicalTransaction() }
    return await toggleWithIntentWithoutTransaction(reason: reason).status
  }

  public func toggleWithIntent(reason: VolumeSnapshot.Reason = .toggle) async
    -> MicrophoneToggleResult
  {
    await acquireLogicalTransaction()
    defer { releaseLogicalTransaction() }
    return await toggleWithIntentWithoutTransaction(reason: reason)
  }

  private func toggleWithIntentWithoutTransaction(reason: VolumeSnapshot.Reason)
    async -> MicrophoneToggleResult
  {
    let status = await refreshWithoutTransaction(preserveLogicalMuteOnDeviceChange: false)
    let targetMuted = status.pendingRestoration ? false : !status.state.isVerifiedMuted
    let intent: MicrophoneTransitionIntent = targetMuted ? .mute : .unmute
    guard status.canToggle else { return MicrophoneToggleResult(status: status, intent: intent) }
    let transitioned: MicrophoneStatus
    if controlMode == .allInputDevices {
      transitioned = await setAllInputDevicesMuted(targetMuted, reason: reason)
    } else {
      transitioned = await setMutedWithoutTransaction(
        targetMuted,
        reason: reason,
        deviceOverride: nil
      )
    }
    return MicrophoneToggleResult(
      status: transitioned,
      intent: intent
    )
  }

  public func setMuted(_ muted: Bool, reason: VolumeSnapshot.Reason) async -> MicrophoneStatus {
    await acquireLogicalTransaction()
    defer { releaseLogicalTransaction() }
    if controlMode == .allInputDevices {
      return await setAllInputDevicesMuted(muted, reason: reason)
    }
    return await setMutedWithoutTransaction(muted, reason: reason, deviceOverride: nil)
  }

  public func setMuted(
    _ muted: Bool,
    reason: VolumeSnapshot.Reason,
    deviceUID: String
  ) async -> MicrophoneStatus {
    await acquireLogicalTransaction()
    defer { releaseLogicalTransaction() }
    if deviceUID == Self.allInputDevicesUID {
      return await setAllInputDevicesMuted(muted, reason: reason)
    }
    do {
      guard let device = try hardware.device(uid: deviceUID) else {
        throw AudioControlError.deviceDisconnected(deviceUID)
      }
      return await setMutedWithoutTransaction(muted, reason: reason, deviceOverride: device)
    } catch let error as AudioControlError {
      return failureStatus(error)
    } catch {
      return failureStatus(.propertyReadFailed(error.localizedDescription))
    }
  }

  public func recoverSavedVolume(deviceUID: String) async -> MicrophoneStatus {
    await acquireLogicalTransaction()
    defer { releaseLogicalTransaction() }
    do {
      guard let device = try hardware.device(uid: deviceUID) else {
        throw AudioControlError.deviceDisconnected(deviceUID)
      }
      guard let snapshot = await snapshots.snapshot(for: deviceUID) else {
        throw AudioControlError.missingRestorationSnapshot(device.name)
      }
      let restored: MicrophoneStatus
      switch snapshot.mechanism {
      case .inputStreamDeactivation:
        // This is primarily a migration/recovery path for snapshots written
        // by older builds. Stream deactivation is not selected as a new
        // production mute unless the provider explicitly proves its
        // cross-process semantics, but restoring the exact saved topology is
        // still safe when the user explicitly asks for recovery.
        restored = await restoreInputStreams(
          device: device,
          requireCurrentlyAllInactive: false
        )
      case .masterVolumeFallback, .perChannelVolumeFallback:
        restored = await restoreVolume(device: device, requireCurrentlyZero: true)
      default:
        throw AudioControlError.unsafeRestoration(
          "The saved muting mechanism cannot be recovered safely.")
      }
      return recordVerified(restored)
    } catch let error as AudioControlError {
      return failureStatus(error)
    } catch {
      return failureStatus(.propertyReadFailed(error.localizedDescription))
    }
  }

  public func savedSnapshots() async -> [VolumeSnapshot] {
    await acquireLogicalTransaction()
    defer { releaseLogicalTransaction() }
    return await snapshots.allSnapshots()
  }

  /// Inputs that are still muted but no longer fall inside the selected control
  /// scope. Narrowing the scope — All System Inputs to a single device, or
  /// repinning — leaves the departing device's mute flag set, and nothing else
  /// in the app can reach it afterwards: native mute deliberately writes no
  /// restoration snapshot, so the recovery paths keyed on one cannot see it.
  /// The result is a microphone that stays silent for every application while
  /// the toggle appears to work on the device that remains in scope.
  ///
  /// Reporting them is deliberately separate from clearing them. A muted
  /// microphone is the safe state, so leaving scope must never silently open
  /// one; the user asks for that explicitly through `clearOutOfScopeMutes`.
  public func outOfScopeMutedDevices() async -> [AudioDeviceDescriptor] {
    await acquireLogicalTransaction()
    defer { releaseLogicalTransaction() }
    return await outOfScopeMutedDevicesWithoutTransaction()
  }

  /// Restores every input reported by `outOfScopeMutedDevices`, using the same
  /// verified transaction an in-scope Unmute uses, so a legacy stream or gain
  /// snapshot is honored rather than bypassed. Returns the inputs that could
  /// not be restored, each with the reason.
  @discardableResult
  public func clearOutOfScopeMutes() async -> [String: String] {
    await acquireLogicalTransaction()
    defer { releaseLogicalTransaction() }
    var failures: [String: String] = [:]
    for device in await outOfScopeMutedDevicesWithoutTransaction() {
      let restored = await setMutedWithoutTransaction(
        false,
        reason: .toggle,
        deviceOverride: device
      )
      if restored.state != .unmuted {
        failures[device.name] = restored.detail ?? "the input could not be verified active."
      }
    }
    return failures
  }

  private func outOfScopeMutedDevicesWithoutTransaction() async -> [AudioDeviceDescriptor] {
    guard controlMode != .allInputDevices else { return [] }
    guard let devices = try? hardware.inputDevices() else { return [] }
    let inScopeUID: String?
    switch controlMode {
    case .allInputDevices: inScopeUID = nil
    case .followSystemDefault: inScopeUID = try? hardware.defaultInputDeviceUID()
    case .pinned(let uid): inScopeUID = uid
    }
    var stranded: [AudioDeviceDescriptor] = []
    for device in devices where device.isAlive && device.uid != inScopeUID {
      // A saved snapshot is itself unfinished business left outside the scope,
      // whether or not the native flag is currently set.
      if await snapshots.snapshot(for: device.uid) != nil {
        stranded.append(device)
        continue
      }
      guard device.capabilities.nativeMuteWritable,
        (try? hardware.readNativeMute(deviceID: device.id)) == true
      else { continue }
      stranded.append(device)
    }
    return stranded
  }

  private func setMutedWithoutTransaction(
    _ muted: Bool,
    reason: VolumeSnapshot.Reason,
    deviceOverride: AudioDeviceDescriptor?
  ) async -> MicrophoneStatus {
    let started = ContinuousClock.now
    var targetDevice: AudioDeviceDescriptor?
    do {
      guard let resolvedDevice = try deviceOverride ?? resolveDevice() else {
        throw AudioControlError.noInputDevice
      }
      targetDevice = resolvedDevice
      guard resolvedDevice.isAlive else {
        throw AudioControlError.deviceDisconnected(resolvedDevice.name)
      }
      let existingSnapshot = await snapshots.snapshot(for: resolvedDevice.uid)
      let device = try currentDevice(uid: resolvedDevice.uid, fallbackName: resolvedDevice.name)
      targetDevice = device
      lastControlledUID = device.uid

      let result: MicrophoneStatus
      if let existingSnapshot,
        existingSnapshot.mechanism == .masterVolumeFallback
          || existingSnapshot.mechanism == .perChannelVolumeFallback
      {
        guard !muted else {
          throw AudioControlError.unsafeRestoration(
            "\(device.name) still has a legacy input-level recovery record. Choose Unmute to restore it before starting a verified hard mute."
          )
        }
        result = await restoreVolume(device: device, requireCurrentlyZero: false)
      } else if !muted, existingSnapshot?.mechanism == .inputStreamDeactivation {
        if device.capabilities.nativeMuteWritable {
          result = await restoreNativeMuteAndLegacyStreams(device: device)
        } else {
          result = await restoreInputStreams(
            device: device,
            requireCurrentlyAllInactive: false
          )
        }
      } else if !muted,
        existingSnapshot == nil,
        device.capabilities.nativeMuteWritable,
        !DeviceMutingPolicy.hasKnownIneffectiveNativeMute(device),
        try hardware.readNativeMute(deviceID: device.id)
      {
        result = try await setNativeMute(false, device: device)
      } else {
        switch preferredMechanism(for: device) {
        case .inputStreamDeactivation:
          result =
            muted
            ? try await muteInputStreams(device: device, reason: reason)
            : await restoreInputStreams(
              device: device,
              requireCurrentlyAllInactive: false
            )
        case .nativeMute:
          result = try await setNativeMute(muted, device: device)
        case .masterVolumeFallback, .perChannelVolumeFallback:
          // Input gain at its minimum is attenuation, not proof of silence.
          throw AudioControlError.unsupportedDevice(device.name)
        case .allInputDevices, .unsupported, .unavailable:
          throw AudioControlError.unsupportedDevice(device.name)
        }
      }

      var timed = recordVerified(result)
      timed.operationLatencyMilliseconds = milliseconds(since: started)
      if timed.state != .operationFailed && timed.state != .unknown {
        logicalMuted = timed.state.isVerifiedMuted
      }
      return timed
    } catch let error as AudioControlError {
      var failed = failureStatus(error, device: targetDevice)
      failed.operationLatencyMilliseconds = milliseconds(since: started)
      return failed
    } catch {
      var failed = failureStatus(
        .propertyWriteFailed(error.localizedDescription), device: targetDevice)
      failed.operationLatencyMilliseconds = milliseconds(since: started)
      return failed
    }
  }

  private func setAllInputDevicesMuted(
    _ muted: Bool,
    reason: VolumeSnapshot.Reason
  ) async -> MicrophoneStatus {
    let started = ContinuousClock.now
    do {
      let devices = try hardware.inputDevices().filter(\.isAlive)
      guard !devices.isEmpty else { throw AudioControlError.noInputDevice }
      let savedUIDs = Set((await snapshots.allSnapshots()).map(\.deviceUID))
      var failures: [String] = []

      for device in devices {
        let mechanism =
          muted
          ? preferredMechanism(for: device)
          : await effectiveMechanism(for: device)
        guard mechanism != .unsupported, mechanism != .unavailable else { continue }

        if !muted {
          let current = try await readStatus(device: device)
          guard savedUIDs.contains(device.uid) || current.state.isVerifiedMuted else { continue }
        }

        let result = await setMutedWithoutTransaction(
          muted,
          reason: reason,
          deviceOverride: device
        )
        if result.state == .operationFailed || result.state == .unsupportedDevice {
          failures.append("\(device.name): \(result.detail ?? "the change was not verified")")
        }
      }

      let connectedUIDs = Set(devices.map(\.uid))
      if !muted {
        let unavailableSavedUIDs = savedUIDs.subtracting(connectedUIDs)
        if !unavailableSavedUIDs.isEmpty {
          failures.append(
            "Saved muted inputs are disconnected and could not be restored: \(unavailableSavedUIDs.sorted().joined(separator: ", "))."
          )
        }
      }

      var result = await refreshAllInputDevices(extraFailures: failures)
      result.operationLatencyMilliseconds = milliseconds(since: started)
      return result
    } catch let error as AudioControlError {
      var failed = failureStatus(error)
      failed.controlMode = .allInputDevices
      failed.mechanism = .allInputDevices
      failed.operationLatencyMilliseconds = milliseconds(since: started)
      return failed
    } catch {
      var failed = failureStatus(.propertyReadFailed(error.localizedDescription))
      failed.controlMode = .allInputDevices
      failed.mechanism = .allInputDevices
      failed.operationLatencyMilliseconds = milliseconds(since: started)
      return failed
    }
  }

  private func refreshAllInputDevices(extraFailures: [String] = []) async -> MicrophoneStatus {
    do {
      let devices = try hardware.inputDevices().filter(\.isAlive)
      guard !devices.isEmpty else {
        lastControlledUID = nil
        logicalMuted = false
        return statusForMissingDevice()
      }

      var statuses: [MicrophoneStatus] = []
      var failures = extraFailures
      for device in devices {
        do {
          statuses.append(try await readStatus(device: device))
        } catch {
          failures.append("\(device.name): \(error.localizedDescription)")
        }
      }

      let saved = await snapshots.allSnapshots()
      let savedUIDs = Set(saved.map(\.deviceUID))
      let connectedUIDs = Set(devices.map(\.uid))
      let disconnectedSavedUIDs = savedUIDs.subtracting(connectedUIDs)
      let controllableDevices = devices.filter {
        let mechanism = preferredMechanism(for: $0)
        return mechanism != .unsupported && mechanism != .unavailable
      }
      let controllable = statuses.filter {
        $0.mechanism != .unsupported && $0.mechanism != .unavailable
      }
      let unsupported = statuses.filter { $0.mechanism == .unsupported }
      let muted = controllable.filter { $0.state.isVerifiedMuted }
      let unrestorableMuted = muted.filter { status in
        guard let uid = status.device?.uid else { return true }
        return !status.canToggle && !savedUIDs.contains(uid)
      }
      let perDeviceFailures = controllable.filter { $0.state == .operationFailed }
      failures.append(
        contentsOf: perDeviceFailures.compactMap { status in
          guard let name = status.device?.name else { return status.detail }
          return "\(name): \(status.detail ?? "the state could not be verified")"
        })

      var details: [String] = []
      if !unsupported.isEmpty {
        let names = unsupported.compactMap(\.device?.name).sorted().joined(separator: ", ")
        if !muted.isEmpty {
          details.append(
            "Muted \(muted.count) controllable input(s), but complete system silence is not verified because MicMute cannot control: \(names)."
          )
        } else {
          details.append(
            "System-wide mode cannot control: \(names). Disconnect or hardware-mute those inputs for complete privacy."
          )
        }
      }
      if !unrestorableMuted.isEmpty {
        let names = unrestorableMuted.compactMap(\.device?.name).sorted().joined(separator: ", ")
        details.append("Muted input volume has no verified restore value: \(names).")
      }
      if !disconnectedSavedUIDs.isEmpty {
        details.append(
          "Muted inputs with saved restoration data are disconnected: \(disconnectedSavedUIDs.sorted().joined(separator: ", "))."
        )
      }
      details.append(contentsOf: failures)

      let state: MicrophoneState
      // Native-mute devices do not need a volume snapshot, but a partial
      // system-wide mute still needs the next toggle to choose unmute.
      let pendingRestoration = !saved.isEmpty || !muted.isEmpty
      if controllableDevices.isEmpty {
        state = .unsupportedDevice
      } else if !failures.isEmpty || !unrestorableMuted.isEmpty
        || !disconnectedSavedUIDs.isEmpty
      {
        state = .operationFailed
      } else if muted.count == controllable.count {
        state = unsupported.isEmpty ? aggregateMutedState(controllable) : .operationFailed
      } else if muted.isEmpty {
        state = pendingRestoration ? .operationFailed : .unmuted
      } else {
        state = .operationFailed
        details.append(
          "Only \(muted.count) of \(controllable.count) controllable inputs are muted."
        )
      }

      let verifiedAt: Date? =
        state == .unmuted || state.isVerifiedMuted ? Date() : nil
      lastControlledUID = Self.allInputDevicesUID
      logicalMuted = state.isVerifiedMuted || pendingRestoration
      return MicrophoneStatus(
        state: state,
        device: aggregateDeviceDescriptor(devices),
        controlMode: .allInputDevices,
        mechanism: .allInputDevices,
        detail: details.isEmpty ? nil : details.joined(separator: " "),
        canToggle: !controllableDevices.isEmpty || pendingRestoration,
        pendingRestoration: pendingRestoration,
        lastVerifiedState: state == .operationFailed ? nil : state,
        lastVerifiedAt: verifiedAt
      )
    } catch let error as AudioControlError {
      var failed = failureStatus(error)
      failed.controlMode = .allInputDevices
      failed.mechanism = .allInputDevices
      return failed
    } catch {
      var failed = failureStatus(.propertyReadFailed(error.localizedDescription))
      failed.controlMode = .allInputDevices
      failed.mechanism = .allInputDevices
      return failed
    }
  }

  private func aggregateMutedState(_ statuses: [MicrophoneStatus]) -> MicrophoneState {
    statuses.allSatisfy { $0.state == .mutedNative }
      ? .mutedNative : .mutedByStreamDeactivation
  }

  private func aggregateDeviceDescriptor(_ devices: [AudioDeviceDescriptor])
    -> AudioDeviceDescriptor
  {
    AudioDeviceDescriptor(
      id: 0,
      uid: Self.allInputDevicesUID,
      name: "All system microphones",
      manufacturer: "MicMute",
      transport: "System-wide",
      inputChannelCount: devices.reduce(0) { $0 + $1.inputChannelCount },
      capabilities: AudioDeviceCapabilities()
    )
  }

  private func resolveDevice() throws -> AudioDeviceDescriptor? {
    switch controlMode {
    case .allInputDevices:
      return nil
    case .followSystemDefault:
      guard let uid = try hardware.defaultInputDeviceUID() else { return nil }
      return try hardware.device(uid: uid)
    case .pinned(let uid):
      return try hardware.device(uid: uid)
    }
  }

  private func readStatus(
    device: AudioDeviceDescriptor,
    reapplyCompletedMute: Bool = true
  ) async throws -> MicrophoneStatus {
    guard device.isAlive else { throw AudioControlError.deviceDisconnected(device.name) }
    let snapshot = await snapshots.snapshot(for: device.uid)
    var device = try currentDevice(uid: device.uid, fallbackName: device.name)

    if let snapshot,
      snapshot.mechanism == .masterVolumeFallback
        || snapshot.mechanism == .perChannelVolumeFallback
    {
      return try await readLegacyVolumeRecoveryStatus(device: device, snapshot: snapshot)
    }

    var mechanism = preferredMechanism(for: device)
    var state: MicrophoneState
    var detail = DeviceMutingPolicy.fallbackDetail(for: device)
    var canToggle = mechanism != .unsupported && mechanism != .unavailable
    var pendingRestoration = false

    if let snapshot, snapshot.mechanism == .inputStreamDeactivation,
      !device.capabilities.nativeMuteWritable
        && device.capabilities.streamDeactivationCrossProcessSafe
    {
      mechanism = .inputStreamDeactivation
      do {
        try validateStreamSnapshot(snapshot, for: device)
        let values = try readInputStreamStates(device: device)
        let phase =
          snapshot.inputStreamPhase
          ?? (snapshot.restorationStartedAt == nil ? .muting : .restoring)
        if values.values.allSatisfy({ !$0 }) {
          if phase == .restoring, values == snapshot.inputStreamStates {
            pendingRestorationUIDs.remove(device.uid)
            try await snapshots.remove(deviceUID: device.uid)
            return try await readStatus(
              device: device,
              reapplyCompletedMute: reapplyCompletedMute
            )
          }
          device = try await verifyAllInputStreamsInactive(
            uid: device.uid,
            fallbackName: device.name,
            expectedSignature: device.inputStreamSignature
          )
          if phase == .muting {
            // A prior process may have exited after the hardware writes but
            // before recording completion. Finish that durable transaction
            // only after the current process has re-verified every stream.
            try await snapshots.save(snapshot.markingInputStreamMuteVerified())
          }
          state = .mutedByStreamDeactivation
          canToggle = true
          pendingRestoration =
            pendingRestorationUIDs.contains(device.uid)
            || phase == .restoring
        } else if phase == .restoring {
          if values == snapshot.inputStreamStates {
            pendingRestorationUIDs.remove(device.uid)
            try await snapshots.remove(deviceUID: device.uid)
            return try await readStatus(
              device: device,
              reapplyCompletedMute: reapplyCompletedMute
            )
          }
          state = .operationFailed
          canToggle = true
          pendingRestoration = true
          detail = appendDetail(
            detail,
            "Input streams were only partially restored. Retry Unmute; the exact original stream states are still saved."
          )
        } else if phase == .muting {
          state = .operationFailed
          canToggle = true
          pendingRestoration = true
          detail = appendDetail(
            detail,
            "A hard-mute transaction was interrupted before every input stream became inactive. Choose Unmute to restore the exact original stream states, then mute again."
          )
        } else if pendingRestorationUIDs.contains(device.uid) {
          state = .operationFailed
          canToggle = true
          pendingRestoration = true
          detail = appendDetail(
            detail,
            "The exact restore state is still pending after an external input-stream change. Retry Unmute only after every input stream is inactive."
          )
        } else {
          // A completed toggle-mute snapshot is a durable user intent. A
          // recording client may reactivate a stream after a restart, before
          // the listener is attached, or between listener deliveries. Reapply
          // the exact stream mute instead of treating that bypass as an
          // authoritative unmute. The snapshot remains available for exact
          // restoration when the user explicitly chooses Unmute.
          guard reapplyCompletedMute else {
            pendingRestorationUIDs.remove(device.uid)
            try await snapshots.remove(deviceUID: device.uid)
            return try await readStatus(
              device: device,
              reapplyCompletedMute: reapplyCompletedMute
            )
          }
          do {
            return try await muteInputStreams(device: device, reason: snapshot.reason)
          } catch let error as AudioControlError {
            state = .operationFailed
            canToggle = true
            pendingRestoration = true
            detail = appendDetail(detail, error.localizedDescription)
          } catch {
            state = .operationFailed
            canToggle = true
            pendingRestoration = true
            detail = appendDetail(
              detail,
              "MicMute could not re-apply the saved hard-mute transaction: \(error.localizedDescription)"
            )
          }
        }
      } catch let error as AudioControlError {
        state = .operationFailed
        canToggle = true
        pendingRestoration = true
        detail = appendDetail(detail, error.localizedDescription)
      } catch {
        state = .operationFailed
        canToggle = true
        pendingRestoration = true
        detail = appendDetail(
          detail,
          "MicMute could not persist the input-stream transaction state: \(error.localizedDescription)"
        )
      }
    } else if let snapshot, snapshot.mechanism == .inputStreamDeactivation {
      // A previous MicMute build may have persisted a stream-deactivation
      // transaction on a device that does not have a provider-verified
      // cross-process stream guarantee. Never report that legacy state as a
      // hard mute. If the device now exposes native mute, its live native
      // read-back is authoritative while the old stream record remains
      // pending for explicit Unmute recovery.
      let nativeMuted =
        device.capabilities.nativeMuteWritable
        ? try hardware.readNativeMute(deviceID: device.id)
        : false
      let detail =
        "A previous stream-mute record is still available, but stream deactivation is not treated as a system-wide privacy boundary on this input. Choose Unmute to restore the saved stream state."
      return MicrophoneStatus(
        state: nativeMuted ? .mutedNative : .operationFailed,
        device: device,
        controlMode: controlMode,
        mechanism: nativeMuted ? .nativeMute : .unsupported,
        detail: nativeMuted
          ? detail + " Native device mute is currently set."
          : detail,
        canToggle: true,
        pendingRestoration: true,
        lastVerifiedState: nativeMuted ? .mutedNative : lastVerifiedStates[device.uid],
        lastVerifiedAt: nativeMuted ? Date() : lastVerifiedDates[device.uid]
      )
    } else {
      switch mechanism {
      case .inputStreamDeactivation:
        let values = try readInputStreamStates(device: device)
        if values.values.allSatisfy({ !$0 }) {
          device = try await verifyAllInputStreamsInactive(
            uid: device.uid,
            fallbackName: device.name,
            expectedSignature: device.inputStreamSignature
          )
          // Without a durable MicMute snapshot this is an externally
          // inactive stream, not a verified user mute. Keep the action
          // available so the next explicit mute creates an intent-bound
          // snapshot and a later Unmute is not trapped in a muted state.
          state = .unmuted
          canToggle = true
          detail = appendDetail(
            detail,
            "Every input stream is inactive, but no MicMute hard-mute transaction is active."
          )
        } else {
          state = .unmuted
        }
      case .nativeMute:
        state = try hardware.readNativeMute(deviceID: device.id) ? .mutedNative : .unmuted
      case .masterVolumeFallback, .perChannelVolumeFallback, .allInputDevices, .unsupported,
        .unavailable:
        state = .unsupportedDevice
        canToggle = false
        detail =
          "This device exposes no writable native mute or independently provider-verified cross-process stream control. Minimum input gain and ordinary stream activity are not treated as silence."
      }
    }

    detail = appendDetail(detail, await activeRecoveryWarningDetail())
    return MicrophoneStatus(
      state: state,
      device: device,
      controlMode: controlMode,
      mechanism: mechanism,
      detail: detail,
      canToggle: canToggle,
      pendingRestoration: pendingRestoration,
      lastVerifiedState: lastVerifiedStates[device.uid],
      lastVerifiedAt: lastVerifiedDates[device.uid]
    )
  }

  private func readLegacyVolumeRecoveryStatus(
    device: AudioDeviceDescriptor,
    snapshot: VolumeSnapshot
  ) async throws -> MicrophoneStatus {
    var detail: String? =
      "A legacy input-level snapshot is available for restoration, but minimum input gain does not verify silence."
    var matchesSavedState = false
    var externallyActive = false

    guard snapshot.channelSignature == device.capabilities.channelSignature else {
      return MicrophoneStatus(
        state: .operationFailed,
        device: device,
        controlMode: controlMode,
        mechanism: snapshot.mechanism,
        detail: appendDetail(
          detail,
          "\(device.name) has a different input-level channel layout; recovery was not attempted."
        ),
        canToggle: true,
        pendingRestoration: true,
        lastVerifiedState: lastVerifiedStates[device.uid],
        lastVerifiedAt: lastVerifiedDates[device.uid]
      )
    }

    switch snapshot.mechanism {
    case .masterVolumeFallback:
      guard let expected = snapshot.masterVolume else {
        throw AudioControlError.unsafeRestoration("The saved master input level is missing.")
      }
      let actual = try hardware.readMasterVolume(deviceID: device.id)
      matchesSavedState = abs(actual - expected) <= Self.verificationTolerance
      externallyActive = actual > Self.zeroTolerance
    case .perChannelVolumeFallback:
      let channels = Set(device.capabilities.writableVolumeChannels)
      guard Set(snapshot.channelVolumes.keys) == channels else {
        throw AudioControlError.unsafeRestoration(
          "The saved input channels do not match the current layout.")
      }
      let actual = try Dictionary(
        uniqueKeysWithValues: channels.map {
          ($0, try hardware.readVolume(channel: $0, deviceID: device.id))
        })
      matchesSavedState = volumesMatch(actual, snapshot.channelVolumes)
      externallyActive = actual.values.contains { $0 > Self.zeroTolerance }
    default:
      throw AudioControlError.unsafeRestoration(
        "The saved muting mechanism is not a legacy input-level snapshot.")
    }

    if matchesSavedState || (snapshot.restorationStartedAt == nil && externallyActive) {
      pendingRestorationUIDs.remove(device.uid)
      try await snapshots.remove(deviceUID: device.uid)
      return MicrophoneStatus(
        state: .unmuted,
        device: device,
        controlMode: controlMode,
        mechanism: preferredMechanism(for: device),
        detail: await activeRecoveryWarningDetail(),
        canToggle: preferredMechanism(for: device) != .unsupported,
        lastVerifiedAt: Date()
      )
    }

    if snapshot.restorationStartedAt != nil, externallyActive {
      detail = appendDetail(
        detail,
        "The input level was only partially restored. Retry Unmute; the verified original remains saved."
      )
    } else {
      detail = appendDetail(
        detail,
        "Choose Unmute to restore the saved input level before starting a new hard-mute transaction."
      )
    }
    detail = appendDetail(detail, await activeRecoveryWarningDetail())
    return MicrophoneStatus(
      state: .operationFailed,
      device: device,
      controlMode: controlMode,
      mechanism: snapshot.mechanism,
      detail: detail,
      canToggle: true,
      pendingRestoration: true,
      lastVerifiedState: lastVerifiedStates[device.uid],
      lastVerifiedAt: lastVerifiedDates[device.uid]
    )
  }

  private func muteInputStreams(
    device: AudioDeviceDescriptor,
    reason: VolumeSnapshot.Reason
  ) async throws -> MicrophoneStatus {
    let existingSnapshot = await snapshots.snapshot(for: device.uid)
    var current = try currentStreamDevice(
      uid: device.uid,
      fallbackName: device.name,
      expectedSignature: device.inputStreamSignature
    )

    if let existingSnapshot {
      guard existingSnapshot.mechanism == .inputStreamDeactivation else {
        throw AudioControlError.unsafeRestoration(
          "\(current.name) has a legacy input-level recovery record that must be restored before hard mute."
        )
      }
      guard existingSnapshot.restorationStartedAt == nil,
        existingSnapshot.inputStreamPhase != .restoring
      else {
        throw AudioControlError.unsafeRestoration(
          "\(current.name) has an interrupted restore transaction. Retry Unmute before starting another hard mute."
        )
      }
      try validateStreamSnapshot(existingSnapshot, for: current)
    }

    let initialStates = try readInputStreamStates(device: current)

    let recoverySnapshot =
      existingSnapshot
      ?? VolumeSnapshot(
        deviceUID: current.uid,
        mechanism: .inputStreamDeactivation,
        channelSignature: current.capabilities.channelSignature,
        reason: reason,
        inputStreamStates: initialStates,
        inputStreamSignature: current.inputStreamSignature
      )
    let createdSnapshot = existingSnapshot == nil
    let mutingSnapshot = recoverySnapshot.markingInputStreamMuteStarted()
    try await snapshots.save(mutingSnapshot)

    // Persistence is an actor hop. Resolve the UID again and ensure the exact
    // state we persisted is still the state immediately preceding our writes.
    current = try currentStreamDevice(
      uid: current.uid,
      fallbackName: current.name,
      expectedSignature: recoverySnapshot.inputStreamSignature
    )
    let stateBeforeWrite = try readInputStreamStates(device: current)
    guard stateBeforeWrite == initialStates else {
      if createdSnapshot {
        try await snapshots.remove(deviceUID: current.uid)
      } else {
        pendingRestorationUIDs.insert(current.uid)
      }
      throw AudioControlError.unsafeRestoration(
        "\(current.name) input-stream state changed while recovery metadata was being saved; hard mute was not attempted."
      )
    }

    do {
      for stream in current.inputStreams {
        try hardware.writeInputStreamActive(false, streamID: stream.id)
      }
    } catch {
      let rolledBack = await rollbackFailedInputStreamMute(
        uid: current.uid,
        fallbackName: current.name,
        expectedSignature: current.inputStreamSignature,
        states: initialStates,
        snapshot: mutingSnapshot,
        removeSnapshotOnSuccess: createdSnapshot
      )
      let suffix =
        rolledBack
        ? " The exact original input-stream states were restored."
        : " Automatic rollback failed; the exact recovery snapshot was retained."
      throw AudioControlError.propertyWriteFailed(error.localizedDescription + suffix)
    }

    do {
      current = try await verifyAllInputStreamsInactive(
        uid: current.uid,
        fallbackName: current.name,
        expectedSignature: current.inputStreamSignature
      )
    } catch {
      let rolledBack = await rollbackFailedInputStreamMute(
        uid: current.uid,
        fallbackName: current.name,
        expectedSignature: current.inputStreamSignature,
        states: initialStates,
        snapshot: mutingSnapshot,
        removeSnapshotOnSuccess: createdSnapshot
      )
      let suffix =
        rolledBack
        ? " The exact original input-stream states were restored."
        : " Automatic rollback failed; the exact recovery snapshot was retained."
      throw AudioControlError.verificationFailed(error.localizedDescription + suffix)
    }

    do {
      try await snapshots.save(recoverySnapshot.markingInputStreamMuteVerified())
    } catch {
      pendingRestorationUIDs.insert(current.uid)
      throw AudioControlError.propertyWriteFailed(
        "Every input stream is inactive, but MicMute could not persist completion of the hard-mute transaction: \(error.localizedDescription)"
      )
    }
    do {
      // Completion persistence is another actor hop. A recording client can
      // reactivate a stream during that interval, so verify the durable
      // completion boundary as well as the hardware write boundary. If the
      // final check fails, retain a muting-phase snapshot; restart/recovery
      // must never mistake this transaction for a completed mute.
      current = try await verifyAllInputStreamsInactive(
        uid: current.uid,
        fallbackName: current.name,
        expectedSignature: current.inputStreamSignature
      )
    } catch {
      pendingRestorationUIDs.insert(current.uid)
      try? await snapshots.save(recoverySnapshot.markingInputStreamMuteStarted())
      throw AudioControlError.verificationFailed(
        "\(current.name) was reactivated while hard-mute completion was being committed; the recovery snapshot was retained."
      )
    }
    pendingRestorationUIDs.remove(current.uid)
    return streamMutedStatus(
      device: current,
      detail: DeviceMutingPolicy.fallbackDetail(for: current),
      pendingRestoration: false
    )
  }

  private func restoreInputStreams(
    device: AudioDeviceDescriptor,
    requireCurrentlyAllInactive: Bool
  ) async -> MicrophoneStatus {
    var snapshotWasFound = false
    do {
      guard let snapshot = await snapshots.snapshot(for: device.uid) else {
        let current = try currentStreamDevice(
          uid: device.uid,
          fallbackName: device.name,
          expectedSignature: device.inputStreamSignature
        )
        let values = try readInputStreamStates(device: current)
        guard values.values.allSatisfy({ !$0 }) else {
          return MicrophoneStatus(
            state: .unmuted,
            device: current,
            controlMode: controlMode,
            mechanism: .inputStreamDeactivation,
            canToggle: true,
            lastVerifiedAt: Date()
          )
        }
        throw AudioControlError.missingRestorationSnapshot(current.name)
      }
      snapshotWasFound = true
      guard snapshot.mechanism == .inputStreamDeactivation else {
        throw AudioControlError.unsafeRestoration(
          "The saved muting mechanism is not input-stream deactivation.")
      }

      var current = try currentStreamDevice(
        uid: device.uid,
        fallbackName: device.name,
        expectedSignature: snapshot.inputStreamSignature
      )
      try validateStreamSnapshot(snapshot, for: current)
      let beforeRestore = try readInputStreamStates(device: current)
      let phase =
        snapshot.inputStreamPhase
        ?? (snapshot.restorationStartedAt == nil ? .muting : .restoring)
      let needsInactivePrecondition =
        requireCurrentlyAllInactive
        || (phase != .muting && snapshot.restorationStartedAt == nil)
      let exactSavedStateIsPresent =
        !requireCurrentlyAllInactive && beforeRestore == snapshot.inputStreamStates
      if needsInactivePrecondition {
        guard exactSavedStateIsPresent || beforeRestore.values.allSatisfy({ !$0 }) else {
          // This is a user-requested restore conflict, not an external
          // activation that can safely discard the saved state. Persist the
          // restoring phase before returning so a restart cannot forget the
          // exact original bits.
          try? await snapshots.save(snapshot.markingRestorationStarted())
          pendingRestorationUIDs.insert(current.uid)
          throw AudioControlError.unsafeRestoration(
            "\(current.name) input streams changed after the snapshot; exact restoration was not attempted."
          )
        }
      }

      let markedSnapshot = snapshot.markingRestorationStarted()
      try await snapshots.save(markedSnapshot)
      pendingRestorationUIDs.insert(current.uid)

      // The save above yields actor ownership, so do not write through stale
      // AudioStreamIDs. Re-resolve them from the persistent UID/topology.
      current = try currentStreamDevice(
        uid: current.uid,
        fallbackName: current.name,
        expectedSignature: snapshot.inputStreamSignature
      )
      try validateStreamSnapshot(snapshot, for: current)
      if needsInactivePrecondition {
        let stateBeforeWrite = try readInputStreamStates(device: current)
        let exactSavedStateIsStillPresent =
          !requireCurrentlyAllInactive && stateBeforeWrite == snapshot.inputStreamStates
        guard exactSavedStateIsStillPresent || stateBeforeWrite.values.allSatisfy({ !$0 }) else {
          throw AudioControlError.unsafeRestoration(
            "\(current.name) input streams changed while restoration metadata was being saved."
          )
        }
      }

      guard let expected = snapshot.inputStreamStates else {
        throw AudioControlError.unsafeRestoration(
          "The exact saved input-stream states are missing.")
      }
      try writeInputStreamStates(expected, device: current)
      current = try await verifyInputStreamStates(
        expected,
        uid: current.uid,
        fallbackName: current.name,
        expectedSignature: current.inputStreamSignature
      )

      // Verification may poll asynchronously; resolve once more before this
      // native-property cleanup can write.
      current = try currentStreamDevice(
        uid: current.uid,
        fallbackName: current.name,
        expectedSignature: snapshot.inputStreamSignature
      )
      try clearBypassedNativeMuteBeforeReportingActive(device: current)
      try await snapshots.remove(deviceUID: current.uid)
      pendingRestorationUIDs.remove(current.uid)
      pendingRecoveryWarnings.removeValue(forKey: current.uid)
      logicalMuted = false
      return MicrophoneStatus(
        // An explicit successful Unmute clears MicMute's intent even when the
        // exact pre-mute state had every stream inactive. The next refresh
        // must not trap the user in a synthetic "muted" state merely because
        // no client currently owns the input stream.
        state: .unmuted,
        device: current,
        controlMode: controlMode,
        mechanism: .inputStreamDeactivation,
        detail: expected.values.contains(true)
          ? nil
          : "The exact original state had every input stream inactive; MicMute is now unmuted.",
        canToggle: true,
        lastVerifiedAt: Date()
      )
    } catch let error as AudioControlError {
      if snapshotWasFound { pendingRestorationUIDs.insert(device.uid) }
      return failureStatus(error, device: device)
    } catch {
      if snapshotWasFound { pendingRestorationUIDs.insert(device.uid) }
      return failureStatus(.propertyWriteFailed(error.localizedDescription), device: device)
    }
  }

  /// Migrates a stream transaction written by an older build on a device that
  /// now has a trustworthy native mute control. The native flag is cleared
  /// first, then the exact saved stream topology is restored. If restoration
  /// fails, the snapshot remains durable and the result stays unverified.
  private func restoreNativeMuteAndLegacyStreams(
    device: AudioDeviceDescriptor
  ) async -> MicrophoneStatus {
    do {
      _ = try await setNativeMute(false, device: device)
    } catch let error as AudioControlError {
      return failureStatus(error, device: device)
    } catch {
      return failureStatus(
        .propertyWriteFailed(error.localizedDescription),
        device: device
      )
    }

    let restored = await restoreInputStreams(
      device: device,
      requireCurrentlyAllInactive: false
    )
    guard restored.state == .unmuted else {
      var failed = restored
      failed.mechanism = .nativeMute
      failed.detail = appendDetail(
        "Native mute was cleared, but the previous stream state is still pending.",
        restored.detail
      )
      failed.canToggle = true
      failed.pendingRestoration = true
      return failed
    }
    var migrated = restored
    migrated.mechanism = .nativeMute
    return migrated
  }

  private func rollbackFailedInputStreamMute(
    uid: String,
    fallbackName: String,
    expectedSignature: String,
    states: [String: Bool],
    snapshot: VolumeSnapshot,
    removeSnapshotOnSuccess: Bool
  ) async -> Bool {
    pendingRestorationUIDs.insert(uid)
    // A rollback is a recovery transaction even when the snapshot predates
    // this mute attempt. Mark it before yielding so a partial rollback cannot
    // later be mistaken for an external activation and discarded.
    try? await snapshots.save(snapshot.markingRestorationStarted())
    do {
      let current = try currentStreamDevice(
        uid: uid,
        fallbackName: fallbackName,
        expectedSignature: expectedSignature
      )
      try writeInputStreamStates(states, device: current)
      _ = try await verifyInputStreamStates(
        states,
        uid: uid,
        fallbackName: fallbackName,
        expectedSignature: expectedSignature
      )
      if removeSnapshotOnSuccess {
        try await snapshots.remove(deviceUID: uid)
      }
      pendingRestorationUIDs.remove(uid)
      return true
    } catch {
      return false
    }
  }

  private func verifyAllInputStreamsInactive(
    uid: String,
    fallbackName: String,
    expectedSignature: String
  ) async throws -> AudioDeviceDescriptor {
    for attempt in 0..<Self.inputStreamPollAttempts {
      let current = try currentStreamDevice(
        uid: uid,
        fallbackName: fallbackName,
        expectedSignature: expectedSignature
      )
      let values = try readInputStreamStates(device: current)
      if values.values.allSatisfy({ !$0 }) {
        var stableDevice = current
        for _ in 0..<Self.inputStreamPollAttempts {
          do {
            try await Task.sleep(for: Self.inputStreamPollInterval)
          } catch {
            throw AudioControlError.operationCancelled
          }
          stableDevice = try currentStreamDevice(
            uid: uid,
            fallbackName: fallbackName,
            expectedSignature: expectedSignature
          )
          let stableValues = try readInputStreamStates(device: stableDevice)
          guard stableValues.values.allSatisfy({ !$0 }) else {
            throw AudioControlError.verificationFailed(
              "\(stableDevice.name) did not retain inactive input streams for the stability interval."
            )
          }
        }
        return stableDevice
      }
      if attempt + 1 < Self.inputStreamPollAttempts {
        do {
          try await Task.sleep(for: Self.inputStreamPollInterval)
        } catch {
          throw AudioControlError.operationCancelled
        }
      }
    }
    throw AudioControlError.verificationFailed(
      "\(fallbackName) still has an active input stream after the bounded verification interval."
    )
  }

  private func verifyInputStreamStates(
    _ expected: [String: Bool],
    uid: String,
    fallbackName: String,
    expectedSignature: String
  ) async throws -> AudioDeviceDescriptor {
    for attempt in 0..<Self.inputStreamPollAttempts {
      let current = try currentStreamDevice(
        uid: uid,
        fallbackName: fallbackName,
        expectedSignature: expectedSignature
      )
      if try readInputStreamStates(device: current) == expected {
        var stableDevice = current
        for _ in 0..<Self.inputStreamPollAttempts {
          do {
            try await Task.sleep(for: Self.inputStreamPollInterval)
          } catch {
            throw AudioControlError.operationCancelled
          }
          stableDevice = try currentStreamDevice(
            uid: uid,
            fallbackName: fallbackName,
            expectedSignature: expectedSignature
          )
          guard try readInputStreamStates(device: stableDevice) == expected else {
            throw AudioControlError.verificationFailed(
              "\(stableDevice.name) did not retain the exact input-stream state for the stability interval."
            )
          }
        }
        return stableDevice
      }
      if attempt + 1 < Self.inputStreamPollAttempts {
        do {
          try await Task.sleep(for: Self.inputStreamPollInterval)
        } catch {
          throw AudioControlError.operationCancelled
        }
      }
    }
    throw AudioControlError.verificationFailed(
      "\(fallbackName) did not restore every exact input-stream active bit.")
  }

  private func currentDevice(uid: String, fallbackName: String) throws
    -> AudioDeviceDescriptor
  {
    guard let device = try hardware.device(uid: uid), device.isAlive else {
      throw AudioControlError.deviceDisconnected(fallbackName)
    }
    return device
  }

  private func currentStreamDevice(
    uid: String,
    fallbackName: String,
    expectedSignature: String?
  ) throws -> AudioDeviceDescriptor {
    let device = try currentDevice(uid: uid, fallbackName: fallbackName)
    guard !device.inputStreams.isEmpty,
      device.inputStreams.allSatisfy(\.isActiveWritable)
    else {
      throw AudioControlError.unsafeRestoration(
        "\(device.name) no longer exposes a complete writable input-stream topology.")
    }
    let keys = device.inputStreams.map(\.topologyKey)
    guard Set(keys).count == keys.count else {
      throw AudioControlError.unsafeRestoration(
        "\(device.name) exposes duplicate input-stream topology keys.")
    }
    if let expectedSignature, device.inputStreamSignature != expectedSignature {
      throw AudioControlError.unsafeRestoration(
        "\(device.name) has a different input-stream topology.")
    }
    return device
  }

  private func validateStreamSnapshot(
    _ snapshot: VolumeSnapshot,
    for device: AudioDeviceDescriptor
  ) throws {
    guard snapshot.mechanism == .inputStreamDeactivation,
      !device.inputStreams.isEmpty,
      device.inputStreams.allSatisfy(\.isActiveWritable),
      snapshot.inputStreamSignature == device.inputStreamSignature,
      let states = snapshot.inputStreamStates,
      Set(states.keys) == Set(device.inputStreams.map(\.topologyKey))
    else {
      throw AudioControlError.unsafeRestoration(
        "\(device.name) input streams do not match the exact saved topology.")
    }
  }

  private func readInputStreamStates(device: AudioDeviceDescriptor) throws -> [String: Bool] {
    var states: [String: Bool] = [:]
    for stream in device.inputStreams {
      guard states[stream.topologyKey] == nil else {
        throw AudioControlError.unsafeRestoration(
          "\(device.name) exposes duplicate input-stream topology keys.")
      }
      states[stream.topologyKey] = try hardware.readInputStreamActive(streamID: stream.id)
    }
    return states
  }

  private func writeInputStreamStates(
    _ states: [String: Bool],
    device: AudioDeviceDescriptor
  ) throws {
    guard Set(states.keys) == Set(device.inputStreams.map(\.topologyKey)) else {
      throw AudioControlError.unsafeRestoration(
        "\(device.name) input-stream topology changed before the write.")
    }
    for stream in device.inputStreams {
      guard let active = states[stream.topologyKey] else {
        throw AudioControlError.unsafeRestoration(
          "The saved state for input stream \(stream.topologyKey) is missing.")
      }
      try hardware.writeInputStreamActive(active, streamID: stream.id)
    }
  }

  private func streamMutedStatus(
    device: AudioDeviceDescriptor,
    detail: String? = nil,
    canToggle: Bool = true,
    pendingRestoration: Bool = false
  ) -> MicrophoneStatus {
    MicrophoneStatus(
      state: .mutedByStreamDeactivation,
      device: device,
      controlMode: controlMode,
      mechanism: .inputStreamDeactivation,
      detail: detail,
      canToggle: canToggle,
      pendingRestoration: pendingRestoration,
      lastVerifiedAt: Date()
    )
  }

  private func setNativeMute(
    _ muted: Bool,
    device: AudioDeviceDescriptor
  ) async throws -> MicrophoneStatus {
    let current = try hardware.readNativeMute(deviceID: device.id)
    if current != muted {
      do {
        try hardware.writeNativeMute(muted, deviceID: device.id)
      } catch {
        throw AudioControlError.propertyWriteFailed(error.localizedDescription)
      }
    }
    let verified = try hardware.readNativeMute(deviceID: device.id)
    guard verified == muted else {
      throw AudioControlError.verificationFailed(
        "\(device.name) returned \(verified ? "muted" : "active") after the write.")
    }
    try? await Task.sleep(for: .milliseconds(35))
    let stable = try hardware.readNativeMute(deviceID: device.id)
    if stable != muted {
      throw AudioControlError.verificationFailed(
        "\(device.name) did not retain the native mute state.")
    }
    return MicrophoneStatus(
      state: muted ? .mutedNative : .unmuted,
      device: device,
      controlMode: controlMode,
      mechanism: .nativeMute,
      canToggle: true,
      lastVerifiedAt: Date()
    )
  }

  private func restoreVolume(device: AudioDeviceDescriptor, requireCurrentlyZero: Bool) async
    -> MicrophoneStatus
  {
    var restorationWriteAttempted = false
    var currentDevice = device
    do {
      guard let snapshot = await snapshots.snapshot(for: device.uid) else {
        throw AudioControlError.missingRestorationSnapshot(device.name)
      }
      currentDevice = try self.currentDevice(uid: device.uid, fallbackName: device.name)
      guard snapshot.channelSignature == currentDevice.capabilities.channelSignature else {
        throw AudioControlError.unsafeRestoration(
          "\(currentDevice.name) has a different channel layout.")
      }
      switch snapshot.mechanism {
      case .masterVolumeFallback:
        guard let value = snapshot.masterVolume else {
          throw AudioControlError.unsafeRestoration("The saved master volume is missing.")
        }
        if requireCurrentlyZero {
          let current = try hardware.readMasterVolume(deviceID: currentDevice.id)
          guard current <= Self.zeroTolerance else {
            throw AudioControlError.unsafeRestoration(
              "The current master volume changed after the snapshot.")
          }
        }
        try await snapshots.save(snapshot.markingRestorationStarted())
        restorationWriteAttempted = true
        currentDevice = try self.currentDevice(
          uid: device.uid,
          fallbackName: device.name
        )
        guard snapshot.channelSignature == currentDevice.capabilities.channelSignature else {
          throw AudioControlError.unsafeRestoration(
            "\(currentDevice.name) changed channel layout before restoration.")
        }
        if requireCurrentlyZero {
          guard
            try hardware.readMasterVolume(deviceID: currentDevice.id) <= Self.zeroTolerance
          else {
            throw AudioControlError.unsafeRestoration(
              "The current master volume changed while restoration metadata was saved.")
          }
        }
        try hardware.writeMasterVolume(value, deviceID: currentDevice.id)
        let verified = try hardware.readMasterVolume(deviceID: currentDevice.id)
        guard abs(verified - value) <= Self.verificationTolerance else {
          throw AudioControlError.verificationFailed(
            "\(currentDevice.name) restored to \(verified), expected \(value).")
        }
      case .perChannelVolumeFallback:
        let expectedChannels = Set(currentDevice.capabilities.writableVolumeChannels)
        guard Set(snapshot.channelVolumes.keys) == expectedChannels else {
          throw AudioControlError.unsafeRestoration(
            "The saved channels do not match the current layout.")
        }
        if requireCurrentlyZero {
          for channel in expectedChannels {
            guard
              try hardware.readVolume(channel: channel, deviceID: currentDevice.id)
                <= Self.zeroTolerance
            else {
              throw AudioControlError.unsafeRestoration(
                "Channel \(channel) changed after the snapshot.")
            }
          }
        }
        try await snapshots.save(snapshot.markingRestorationStarted())
        restorationWriteAttempted = true
        currentDevice = try self.currentDevice(
          uid: device.uid,
          fallbackName: device.name
        )
        guard
          Set(snapshot.channelVolumes.keys)
            == Set(currentDevice.capabilities.writableVolumeChannels)
        else {
          throw AudioControlError.unsafeRestoration(
            "The input channel layout changed before restoration.")
        }
        if requireCurrentlyZero {
          for channel in snapshot.channelVolumes.keys {
            guard
              try hardware.readVolume(channel: channel, deviceID: currentDevice.id)
                <= Self.zeroTolerance
            else {
              throw AudioControlError.unsafeRestoration(
                "Channel \(channel) changed while restoration metadata was saved.")
            }
          }
        }
        for channel in snapshot.channelVolumes.keys.sorted() {
          guard let volume = snapshot.channelVolumes[channel] else { continue }
          try hardware.writeVolume(volume, channel: channel, deviceID: currentDevice.id)
        }
        for channel in snapshot.channelVolumes.keys.sorted() {
          guard let expected = snapshot.channelVolumes[channel] else { continue }
          let verified = try hardware.readVolume(
            channel: channel,
            deviceID: currentDevice.id
          )
          guard abs(verified - expected) <= Self.verificationTolerance else {
            throw AudioControlError.verificationFailed(
              "\(currentDevice.name) channel \(channel) restored to \(verified), expected \(expected)."
            )
          }
        }
      default:
        throw AudioControlError.unsafeRestoration(
          "The saved muting mechanism is not a volume fallback.")
      }
      try clearBypassedNativeMuteBeforeReportingActive(device: currentDevice)
      pendingRestorationUIDs.remove(device.uid)
      pendingRecoveryWarnings.removeValue(forKey: device.uid)
      try await snapshots.remove(deviceUID: device.uid)
      logicalMuted = false
      return MicrophoneStatus(
        state: .unmuted,
        device: currentDevice,
        controlMode: controlMode,
        mechanism: preferredMechanism(for: currentDevice),
        canToggle: true,
        lastVerifiedState: lastVerifiedStates[device.uid],
        lastVerifiedAt: Date()
      )
    } catch let error as AudioControlError {
      if restorationWriteAttempted { pendingRestorationUIDs.insert(device.uid) }
      return failureStatus(error, device: currentDevice)
    } catch {
      if restorationWriteAttempted { pendingRestorationUIDs.insert(device.uid) }
      return failureStatus(
        .propertyWriteFailed(error.localizedDescription),
        device: currentDevice
      )
    }
  }

  private func restorePreviousDeviceIfAppropriate(uid: String) async -> String? {
    guard let snapshot = await snapshots.snapshot(for: uid) else { return nil }
    guard let device = try? hardware.device(uid: uid) else {
      let warning =
        "The previous microphone is unavailable; its exact recovery snapshot remains saved. Reconnect and select that microphone in Audio settings, then choose Retry Unmute."
      pendingRecoveryWarnings[uid] = warning
      return warning
    }
    switch snapshot.mechanism {
    case .inputStreamDeactivation:
      let restored = await restoreInputStreams(
        device: device,
        requireCurrentlyAllInactive: true
      )
      if restored.state == .operationFailed {
        let warning =
          "The previous microphone was not fully restored: \(restored.detail ?? "reconnect and select it in Audio settings, then choose Retry Unmute.")"
        pendingRecoveryWarnings[uid] = warning
        return warning
      }
      pendingRecoveryWarnings.removeValue(forKey: uid)
      return nil
    case .masterVolumeFallback, .perChannelVolumeFallback:
      let restored = await restoreVolume(device: device, requireCurrentlyZero: true)
      if restored.state == .operationFailed {
        let warning =
          "The previous microphone was not fully restored: \(restored.detail ?? "reconnect and select it in Audio settings, then choose Retry Unmute.")"
        pendingRecoveryWarnings[uid] = warning
        return warning
      }
      pendingRecoveryWarnings.removeValue(forKey: uid)
      return nil
    default:
      return nil
    }
  }

  private func effectiveMechanism(for device: AudioDeviceDescriptor) async -> MutingMechanism {
    if let snapshot = await snapshots.snapshot(for: device.uid) {
      return snapshot.mechanism
    }
    return preferredMechanism(for: device)
  }

  /// The production Core Audio provider does not claim that stream
  /// deactivation is a cross-process privacy boundary. Keep the legacy
  /// transaction machinery available only for a provider that explicitly
  /// marks that capability as verified; native device mute always wins.
  private func preferredMechanism(for device: AudioDeviceDescriptor) -> MutingMechanism {
    DeviceMutingPolicy.preferredMechanism(
      for: device,
      allowVerifiedStreamDeactivation:
        device.capabilities.streamDeactivationCrossProcessSafe
    )
  }

  private func clearBypassedNativeMuteBeforeReportingActive(
    device: AudioDeviceDescriptor
  ) throws {
    guard DeviceMutingPolicy.hasKnownIneffectiveNativeMute(device),
      device.capabilities.nativeMuteWritable
    else { return }
    if try hardware.readNativeMute(deviceID: device.id) {
      try hardware.writeNativeMute(false, deviceID: device.id)
    }
    guard try !hardware.readNativeMute(deviceID: device.id) else {
      throw AudioControlError.verificationFailed(
        "\(device.name) retained its unreliable native mute flag after restoration."
      )
    }
  }

  private func statusForMissingDevice() -> MicrophoneStatus {
    switch controlMode {
    case .allInputDevices:
      MicrophoneStatus(
        state: .noInputDevice,
        device: nil,
        controlMode: controlMode,
        mechanism: .allInputDevices,
        detail: AudioControlError.noInputDevice.localizedDescription,
        canToggle: false
      )
    case .followSystemDefault:
      MicrophoneStatus(
        state: .noInputDevice,
        device: nil,
        controlMode: controlMode,
        mechanism: .unavailable,
        detail: AudioControlError.noInputDevice.localizedDescription,
        canToggle: false
      )
    case .pinned(let uid):
      MicrophoneStatus(
        state: .deviceDisconnected,
        device: nil,
        controlMode: controlMode,
        mechanism: .unavailable,
        detail: "The pinned microphone (\(uid)) is disconnected.",
        canToggle: false
      )
    }
  }

  private func failureStatus(_ error: AudioControlError, device: AudioDeviceDescriptor? = nil)
    -> MicrophoneStatus
  {
    let state: MicrophoneState
    switch error {
    case .noInputDevice: state = .noInputDevice
    case .deviceDisconnected: state = .deviceDisconnected
    case .unsupportedDevice: state = .unsupportedDevice
    default: state = .operationFailed
    }
    return MicrophoneStatus(
      state: state,
      device: device,
      controlMode: controlMode,
      mechanism: device.map { preferredMechanism(for: $0) } ?? .unavailable,
      detail: error.localizedDescription,
      canToggle: device.map {
        let mechanism = preferredMechanism(for: $0)
        return mechanism != .unsupported && mechanism != .unavailable
      } ?? false,
      pendingRestoration: device.map { pendingRestorationUIDs.contains($0.uid) } ?? false,
      lastVerifiedState: device.flatMap { lastVerifiedStates[$0.uid] },
      lastVerifiedAt: device.flatMap { lastVerifiedDates[$0.uid] }
    )
  }

  private func recordVerified(_ status: MicrophoneStatus) -> MicrophoneStatus {
    var recorded = status
    if let uid = status.device?.uid,
      status.state == .unmuted || status.state.isVerifiedMuted
    {
      let verifiedAt = status.lastVerifiedAt ?? Date()
      lastVerifiedStates[uid] = status.state
      lastVerifiedDates[uid] = verifiedAt
      recorded.lastVerifiedState = status.state
      recorded.lastVerifiedAt = verifiedAt
    }
    return recorded
  }

  private func volumesMatch(_ actual: [UInt32: Float], _ expected: [UInt32: Float]) -> Bool {
    guard Set(actual.keys) == Set(expected.keys) else { return false }
    return actual.allSatisfy { channel, value in
      guard let expectedValue = expected[channel] else { return false }
      return abs(value - expectedValue) <= Self.verificationTolerance
    }
  }

  private func activeRecoveryWarningDetail() async -> String? {
    for uid in Array(pendingRecoveryWarnings.keys) {
      if await snapshots.snapshot(for: uid) == nil {
        pendingRecoveryWarnings.removeValue(forKey: uid)
      }
    }
    let warnings = pendingRecoveryWarnings.values.sorted()
    return warnings.isEmpty ? nil : warnings.joined(separator: " ")
  }

  private func appendDetail(_ existing: String?, _ addition: String?) -> String? {
    guard let addition, !addition.isEmpty else { return existing }
    guard let existing, !existing.isEmpty else { return addition }
    return existing + " " + addition
  }

  private func acquireLogicalTransaction() async {
    if !logicalTransactionActive {
      logicalTransactionActive = true
      return
    }
    await withCheckedContinuation { continuation in
      logicalTransactionWaiters.append(continuation)
    }
  }

  private func releaseLogicalTransaction() {
    guard !logicalTransactionWaiters.isEmpty else {
      logicalTransactionActive = false
      return
    }
    let next = logicalTransactionWaiters.removeFirst()
    next.resume()
  }

  private func milliseconds(since started: ContinuousClock.Instant) -> Double {
    let duration = started.duration(to: .now)
    return Double(duration.components.seconds) * 1_000
      + Double(duration.components.attoseconds) / 1_000_000_000_000_000
  }
}
