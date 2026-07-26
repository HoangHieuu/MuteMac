import Foundation

public enum DeviceMutingPolicy {
  /// Compatibility hook for snapshots and UI code written before the
  /// device-level mute path became the primary mechanism. There are no
  /// hard-coded UID exceptions: Core Audio capability inspection is the
  /// authority for the current device and OS.
  static func hasKnownIneffectiveNativeMute(_ device: AudioDeviceDescriptor) -> Bool {
    false
  }

  public static func preferredMechanism(for device: AudioDeviceDescriptor) -> MutingMechanism {
    // kAudioDevicePropertyMute is applied by Core Audio below individual
    // clients, so an already-open browser/meeting capture path receives
    // muted samples. This is the same mechanism used by Mic Drop.
    if device.capabilities.nativeMuteWritable { return .nativeMute }

    // kAudioStreamPropertyIsActive can be useful for diagnostics and legacy
    // recovery, but setting it does not guarantee that an arbitrary existing
    // HAL client stops receiving samples. Never present that property as a
    // system-wide privacy boundary.
    return .unsupported
  }

  /// Selects the native policy, with an explicitly provider-verified stream
  /// compatibility exception. The public one-argument policy is intentionally
  /// strict; only a hardware provider that has evidence that stream
  /// deactivation is cross-process safe may opt in.
  static func preferredMechanism(
    for device: AudioDeviceDescriptor,
    allowVerifiedStreamDeactivation: Bool
  ) -> MutingMechanism {
    if device.capabilities.nativeMuteWritable { return .nativeMute }
    guard allowVerifiedStreamDeactivation,
      !device.inputStreams.isEmpty,
      device.inputStreams.allSatisfy(\.isActiveWritable)
    else {
      return .unsupported
    }
    return .inputStreamDeactivation
  }

  static func bypassesNativeMute(for device: AudioDeviceDescriptor) -> Bool {
    false
  }

  public static func fallbackDetail(for device: AudioDeviceDescriptor) -> String? {
    guard !device.capabilities.nativeMuteWritable else { return nil }
    if device.capabilities.streamDeactivationCrossProcessSafe {
      return nil
    }
    return
      "This input does not expose a writable device-level Core Audio mute control. Stream activity and minimum gain are not treated as silence."
  }
}
