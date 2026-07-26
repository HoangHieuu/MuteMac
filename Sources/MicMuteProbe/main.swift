import Darwin
import Foundation
import MicMuteCore

enum ProbeError: Error, LocalizedError {
  case usage(String)
  case deviceNotFound(String)
  case unsafeUnmute(String)

  var errorDescription: String? {
    switch self {
    case .usage(let message), .deviceNotFound(let message), .unsafeUnmute(let message): message
    }
  }
}

@main
struct MicMuteProbe {
  static func main() async {
    do {
      let arguments = Array(CommandLine.arguments.dropFirst())
      try await run(arguments)
    } catch {
      FileHandle.standardError.write(Data("micmute-probe: \(error.localizedDescription)\n".utf8))
      exit(1)
    }
  }

  private static func run(_ arguments: [String]) async throws {
    let command = arguments.first ?? "list"
    let hardware = CoreAudioHardware()
    switch command {
    case "list":
      try list(hardware)
    case "status":
      let mode = try controlMode(arguments: Array(arguments.dropFirst()), hardware: hardware)
      let controller = MicrophoneController(
        hardware: hardware,
        snapshots: InMemoryVolumeSnapshotStore(),
        controlMode: mode
      )
      printStatus(await controller.refresh(preserveLogicalMuteOnDeviceChange: false))
    case "roundtrip":
      guard arguments.contains("--confirm-audio-change") else {
        throw ProbeError.usage(
          "roundtrip requires --confirm-audio-change because it temporarily mutes a live input device"
        )
      }
      let mode = try controlMode(arguments: Array(arguments.dropFirst()), hardware: hardware)
      let snapshots = InMemoryVolumeSnapshotStore()
      let controller = MicrophoneController(
        hardware: hardware,
        snapshots: snapshots,
        controlMode: mode
      )
      let initial = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
      guard initial.state == .unmuted else {
        throw ProbeError.unsafeUnmute(
          "\(initial.device?.name ?? "The selected device") is not verified active; the probe will not risk unmuting it"
        )
      }
      print("Initial:")
      printStatus(initial)
      if mode == .allInputDevices {
        await printPerDeviceStatuses(hardware: hardware, snapshots: snapshots)
      }
      let muted = await controller.setMuted(true, reason: .toggle)
      print("After mute:")
      printStatus(muted)
      if mode == .allInputDevices {
        await printPerDeviceStatuses(hardware: hardware, snapshots: snapshots)
      }
      let muteApplied = muted.state.isVerifiedMuted || muted.pendingRestoration
      let held: MicrophoneStatus
      if muteApplied {
        try? await Task.sleep(for: .milliseconds(150))
        held = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
        print("After 150 ms dwell:")
        printStatus(held)
        if mode == .allInputDevices {
          await printPerDeviceStatuses(hardware: hardware, snapshots: snapshots)
        }
      } else {
        held = muted
      }
      let restored = await controller.setMuted(false, reason: .toggle)
      print("After restore:")
      printStatus(restored)
      if mode == .allInputDevices {
        await printPerDeviceStatuses(hardware: hardware, snapshots: snapshots)
      }
      guard restored.state == .unmuted else {
        throw ProbeError.usage(restored.detail ?? "restore verification failed")
      }
      guard muteApplied else {
        throw ProbeError.usage(muted.detail ?? "mute verification failed")
      }
      guard held.state.isVerifiedMuted || held.pendingRestoration else {
        throw ProbeError.usage("the input set did not remain muted for the verification dwell")
      }
      guard muted.state.isVerifiedMuted, held.state.isVerifiedMuted else {
        throw ProbeError.usage(
          "controllable inputs were restored safely, but not every connected system input could be verified muted: \(muted.detail ?? held.detail ?? "unknown input")"
        )
      }
    case "native-roundtrip":
      guard arguments.contains("--confirm-audio-change") else {
        throw ProbeError.usage(
          "native-roundtrip requires --confirm-audio-change because it temporarily mutes a live input device"
        )
      }
      let selectedDevices: [AudioDeviceDescriptor]
      if arguments.contains("--all-inputs") {
        guard !arguments.contains("--uid") else {
          throw ProbeError.usage("choose either --all-inputs or --uid, not both")
        }
        selectedDevices = try hardware.inputDevices().filter(\.isAlive)
      } else if let index = arguments.firstIndex(of: "--uid") {
        guard arguments.indices.contains(index + 1) else {
          throw ProbeError.usage("--uid requires a device UID")
        }
        let uid = arguments[index + 1]
        guard let device = try hardware.device(uid: uid) else {
          throw ProbeError.deviceNotFound("no connected input device has UID \(uid)")
        }
        selectedDevices = [device]
      } else {
        guard let uid = try hardware.defaultInputDeviceUID(),
          let device = try hardware.device(uid: uid)
        else {
          throw ProbeError.deviceNotFound("the system has no default input device")
        }
        selectedDevices = [device]
      }
      guard !selectedDevices.isEmpty else {
        throw ProbeError.deviceNotFound("no connected input devices were found")
      }
      var failures: [String] = []
      var writableDeviceCount = 0
      for device in selectedDevices {
        print("Native mute roundtrip: \(device.name) (\(device.uid))")
        guard device.capabilities.nativeMuteWritable else {
          print("  skipped: native mute is not writable")
          continue
        }
        writableDeviceCount += 1
        let original = try hardware.readNativeMute(deviceID: device.id)
        print("  initial: \(original ? "muted" : "active")")
        do {
          if arguments.contains("--exercise-transition") {
            try hardware.writeNativeMute(false, deviceID: device.id)
            let activeImmediate = try hardware.readNativeMute(deviceID: device.id)
            try await Task.sleep(for: .milliseconds(150))
            let activeStable = try hardware.readNativeMute(deviceID: device.id)
            print(
              "  after active transition: immediate=\(activeImmediate), stable=\(activeStable)"
            )
            guard !activeImmediate, !activeStable else {
              throw ProbeError.usage("native mute did not clear during transition exercise")
            }
          }
          try hardware.writeNativeMute(true, deviceID: device.id)
          let immediate = try hardware.readNativeMute(deviceID: device.id)
          try await Task.sleep(for: .milliseconds(150))
          let stable = try hardware.readNativeMute(deviceID: device.id)
          print("  after mute: immediate=\(immediate), stable=\(stable)")
          guard immediate, stable else {
            throw ProbeError.usage("native mute did not remain set")
          }
        } catch {
          try? hardware.writeNativeMute(original, deviceID: device.id)
          failures.append("\(device.name): \(error.localizedDescription)")
          continue
        }
        do {
          try hardware.writeNativeMute(original, deviceID: device.id)
          let restored = try hardware.readNativeMute(deviceID: device.id)
          print("  restored: \(restored ? "muted" : "active")")
          guard restored == original else {
            throw ProbeError.usage("native mute did not restore its original state")
          }
        } catch {
          failures.append("\(device.name): restoration failed: \(error.localizedDescription)")
        }
      }
      if writableDeviceCount == 0 {
        throw ProbeError.usage("none of the selected inputs exposes a writable native mute")
      }
      if !failures.isEmpty {
        throw ProbeError.usage(failures.joined(separator: " "))
      }
    case "recover":
      guard arguments.contains("--confirm-audio-change") else {
        throw ProbeError.usage(
          "recover requires --confirm-audio-change because it restores saved live input state"
        )
      }
      let store = FileVolumeSnapshotStore()
      let saved = await store.allSnapshots()
      let requestedUID: String?
      if let index = arguments.firstIndex(of: "--uid") {
        guard arguments.indices.contains(index + 1) else {
          throw ProbeError.usage("--uid requires a device UID")
        }
        requestedUID = arguments[index + 1]
      } else {
        requestedUID = nil
      }
      let selected = saved.filter { requestedUID == nil || $0.deviceUID == requestedUID }
      guard !selected.isEmpty else {
        throw ProbeError.usage("no matching saved MicMute restoration exists")
      }
      let controller = MicrophoneController(hardware: hardware, snapshots: store)
      var failures: [String] = []
      for snapshot in selected {
        print("Recovering \(snapshot.deviceUID):")
        let restored = await controller.setMuted(
          false,
          reason: .toggle,
          deviceUID: snapshot.deviceUID
        )
        printStatus(restored)
        if restored.state != .unmuted {
          failures.append(restored.detail ?? "\(snapshot.deviceUID) was not restored")
        }
      }
      if !failures.isEmpty { throw ProbeError.usage(failures.joined(separator: " ")) }
    case "help", "--help", "-h":
      printUsage()
    default:
      throw ProbeError.usage("unknown command '\(command)'\n\n\(usage)")
    }
  }

  private static func list(_ hardware: CoreAudioHardware) throws {
    let defaultUID = try hardware.defaultInputDeviceUID()
    let devices = try hardware.inputDevices()
    if devices.isEmpty { print("No input devices found.") }
    for device in devices {
      print("\(device.uid == defaultUID ? "*" : " ") \(device.name)")
      print("  UID: \(device.uid)")
      if let manufacturer = device.manufacturer { print("  Manufacturer: \(manufacturer)") }
      print(
        "  Transport: \(device.transport); input channels: \(device.inputChannelCount); alive: \(device.isAlive)"
      )
      print(
        "  Native mute: \(device.capabilities.hasNativeMute ? (device.capabilities.nativeMuteWritable ? "writable" : "read-only") : "unavailable")"
      )
      print(
        "  Master volume: \(device.capabilities.hasMasterVolume ? (device.capabilities.masterVolumeWritable ? "writable" : "read-only") : "unavailable")"
      )
      print(
        "  Writable channels: \(device.capabilities.writableVolumeChannels.map(String.init).joined(separator: ",").nilIfEmpty ?? "none")"
      )
      let streamSummary = device.inputStreams.map {
        "\($0.topologyKey)=\($0.isActive ? "active" : "inactive")\($0.isActiveWritable ? "/writable" : "/read-only")"
      }.joined(separator: ", ")
      print("  Input streams: \(streamSummary.nilIfEmpty ?? "none")")
      print("  Advertised strategy: \(device.capabilities.preferredMechanism.displayName)")
      print("  Selected policy: \(DeviceMutingPolicy.preferredMechanism(for: device).displayName)")
    }
  }

  private static func controlMode(arguments: [String], hardware: CoreAudioHardware) throws
    -> DeviceControlMode
  {
    if arguments.contains("--all-inputs") {
      guard !arguments.contains("--uid") else {
        throw ProbeError.usage("choose either --all-inputs or --uid, not both")
      }
      return .allInputDevices
    }
    if let index = arguments.firstIndex(of: "--uid") {
      guard arguments.indices.contains(index + 1) else {
        throw ProbeError.usage("--uid requires a device UID")
      }
      let uid = arguments[index + 1]
      guard try hardware.device(uid: uid) != nil else {
        throw ProbeError.deviceNotFound("no connected input device has UID \(uid)")
      }
      return .pinned(uid: uid)
    }
    return .followSystemDefault
  }

  private static func printStatus(_ status: MicrophoneStatus) {
    print("  Device: \(status.device?.name ?? "none")")
    print("  UID: \(status.device?.uid ?? "none")")
    print("  State: \(status.state.rawValue)")
    print("  Mechanism: \(status.mechanism.displayName)")
    print("  Verified: \(status.lastVerifiedAt == nil ? "no" : "yes")")
    if let latency = status.operationLatencyMilliseconds {
      print(String(format: "  Latency: %.2f ms", latency))
    }
    if let detail = status.detail { print("  Detail: \(detail)") }
  }

  private static func printPerDeviceStatuses(
    hardware: CoreAudioHardware,
    snapshots: InMemoryVolumeSnapshotStore
  ) async {
    print("  Per-device read-back:")
    guard let devices = try? hardware.inputDevices() else {
      print("  - unavailable: device enumeration failed")
      return
    }
    for device in devices {
      let controller = MicrophoneController(
        hardware: hardware,
        snapshots: snapshots,
        controlMode: .pinned(uid: device.uid)
      )
      let status = await controller.refresh(preserveLogicalMuteOnDeviceChange: false)
      let physicalValue: String
      switch status.mechanism {
      case .nativeMute:
        physicalValue =
          (try? hardware.readNativeMute(deviceID: device.id)).map { "nativeMute=\($0)" }
          ?? "nativeMute=unreadable"
      case .inputStreamDeactivation:
        let values = device.inputStreams.map { stream in
          (try? hardware.readInputStreamActive(streamID: stream.id)).map {
            "\(stream.topologyKey)=\($0 ? "active" : "inactive")"
          } ?? "\(stream.topologyKey)=unreadable"
        }
        physicalValue = "streams=[\(values.joined(separator: ","))]"
      case .masterVolumeFallback:
        physicalValue =
          (try? hardware.readMasterVolume(deviceID: device.id)).map {
            String(format: "master=%.4f", $0)
          } ?? "master=unreadable"
      case .perChannelVolumeFallback:
        let values = device.capabilities.writableVolumeChannels.compactMap { channel in
          (try? hardware.readVolume(channel: channel, deviceID: device.id)).map {
            String(format: "%u=%.4f", channel, $0)
          }
        }
        physicalValue = "channels=[\(values.joined(separator: ","))]"
      case .allInputDevices, .unsupported, .unavailable:
        physicalValue = "no-writable-control"
      }
      print(
        "  - \(device.name): \(status.state.rawValue) via \(status.mechanism.displayName); \(physicalValue)"
      )
    }
  }

  private static let usage = """
    Usage:
      micmute-probe list
      micmute-probe status [--all-inputs | --uid DEVICE_UID]
      micmute-probe roundtrip [--all-inputs | --uid DEVICE_UID] --confirm-audio-change
      micmute-probe native-roundtrip [--all-inputs | --uid DEVICE_UID] --confirm-audio-change
      micmute-probe recover [--uid DEVICE_UID] --confirm-audio-change

    list and status never change device state. roundtrip runs only when the
      selected input scope is verified active, then mutes, verifies, restores, and
      verifies again. It always attempts restoration after any applied partial
      system-wide mute, and refuses to unmute an initially muted or unknown input.
      Add --exercise-transition to native-roundtrip to exercise active -> muted ->
      original native-flag transitions while preserving the original flag.
    recover reads MicMute's durable UID-bound snapshots and explicitly restores
    native flags plus legacy stream/volume state. Quit MicMute first.
    """

  private static func printUsage() { print(usage) }
}

extension String {
  fileprivate var nilIfEmpty: String? { isEmpty ? nil : self }
}
