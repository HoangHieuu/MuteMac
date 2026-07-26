import AppKit
import MicMuteCore
import SwiftUI

extension MicrophoneState {
  var title: String {
    switch self {
    case .unmuted: "Microphone On"
    case .mutedNative, .mutedByStreamDeactivation: "Microphone Muted"
    case .mutedByVolumeFallback: "Mute Not Verified"
    case .deviceDisconnected: "Microphone Disconnected"
    case .noInputDevice: "No Input Device"
    case .unsupportedDevice: "Microphone Unsupported"
    case .permissionRequired: "Shortcut Permission Required"
    case .operationFailed: "Mute Not Verified"
    case .unknown: "Microphone State Unknown"
    }
  }

  var systemImage: String {
    switch self {
    case .unmuted: "mic.fill"
    case .mutedNative, .mutedByStreamDeactivation: "mic.slash.fill"
    case .deviceDisconnected, .noInputDevice: "mic.badge.xmark"
    case .permissionRequired: "keyboard.badge.ellipsis"
    case .mutedByVolumeFallback, .unsupportedDevice, .operationFailed, .unknown:
      "exclamationmark.triangle.fill"
    }
  }

  var tint: Color {
    switch self {
    case .unmuted: Color(red: 0.20, green: 0.78, blue: 0.35)
    case .mutedNative, .mutedByStreamDeactivation:
      Color(red: 1.0, green: 0.27, blue: 0.23)
    default: Color(red: 1.0, green: 0.62, blue: 0.04)
    }
  }

  var accessibilityDescription: String {
    switch self {
    case .unmuted: "Microphone active and verified"
    case .mutedNative: "Microphone muted and verified using native mute"
    case .mutedByStreamDeactivation:
      "Microphone muted and verified with the provider's compatible input-stream control"
    case .mutedByVolumeFallback:
      "Input gain is at minimum, but microphone silence is not verified"
    case .deviceDisconnected: "Controlled microphone disconnected"
    case .noInputDevice: "No microphone available"
    case .unsupportedDevice: "Controlled microphone cannot be muted"
    case .permissionRequired: "Global shortcut permission required"
    case .operationFailed: "Microphone operation failed and mute is not verified"
    case .unknown: "Microphone state is unknown"
    }
  }
}

struct VerificationRing: View {
  let state: MicrophoneState
  var size: CGFloat = 72

  var body: some View {
    ZStack {
      Circle()
        .stroke(state.tint.opacity(0.20), lineWidth: 7)
      Circle()
        .trim(from: 0, to: state == .unknown ? 0.68 : 1)
        .stroke(state.tint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
        .rotationEffect(.degrees(-90))
      Circle()
        .fill(state.isVerifiedMuted || state == .unmuted ? state.tint.opacity(0.13) : .clear)
        .padding(10)
      Image(systemName: state.systemImage)
        .font(.system(size: size * 0.30, weight: .semibold))
        .foregroundStyle(state.tint)
        .symbolRenderingMode(.hierarchical)
    }
    .frame(width: size, height: size)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(state.accessibilityDescription)
  }
}
