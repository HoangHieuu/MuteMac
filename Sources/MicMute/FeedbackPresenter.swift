import AppKit
import MicMuteCore
import SwiftUI

enum OverlayTone: Equatable {
  case live
  case muted
  case warning

  var color: Color {
    switch self {
    case .live: Color(red: 0.22, green: 0.85, blue: 0.47)
    case .muted: Color(red: 1.00, green: 0.31, blue: 0.28)
    case .warning: Color(red: 1.00, green: 0.65, blue: 0.14)
    }
  }
}

struct OverlayPresentation: Equatable {
  let headline: String
  let deviceName: String
  let verification: String
  let detail: String?
  let systemImage: String
  let tone: OverlayTone
  let isFailure: Bool

  init(
    status: MicrophoneStatus,
    intent: MicrophoneTransitionIntent,
    detailedErrors: Bool
  ) {
    deviceName = status.device?.name ?? "No controlled microphone"

    switch status.state {
    case .unmuted:
      headline = "LIVE"
      verification = "VERIFIED · INPUT ON"
      detail = nil
      systemImage = "mic.fill"
      tone = .live
      isFailure = false
    case .mutedNative, .mutedByStreamDeactivation:
      headline = "MUTED"
      verification = "VERIFIED · INPUT OFF"
      detail = nil
      systemImage = "mic.slash.fill"
      tone = .muted
      isFailure = false
    case .mutedByVolumeFallback:
      headline = "MUTE NOT VERIFIED"
      verification = "MINIMUM GAIN · MAY BE LIVE"
      detail = detailedErrors ? status.detail : nil
      systemImage = "exclamationmark.triangle.fill"
      tone = .warning
      isFailure = true
    case .operationFailed:
      headline = intent == .mute ? "MUTE FAILED" : "UNMUTE FAILED"
      verification =
        intent == .mute
        ? "NOT VERIFIED · MAY BE LIVE"
        : "NOT VERIFIED · MAY BE MUTED"
      detail = detailedErrors ? status.detail : nil
      systemImage = "exclamationmark.triangle.fill"
      tone = .warning
      isFailure = true
    case .deviceDisconnected, .noInputDevice, .unsupportedDevice, .permissionRequired, .unknown:
      headline = status.state.title.uppercased()
      verification = "ACTION NOT COMPLETED"
      detail = detailedErrors ? status.detail : nil
      systemImage = status.state.systemImage
      tone = .warning
      isFailure = true
    }
  }

  var accessibilityLabel: String {
    [headline, verification, deviceName, detail]
      .compactMap { $0 }
      .joined(separator: ". ")
  }
}

@MainActor
final class FeedbackPresenter {
  private var windowController: NSWindowController?
  private var dismissalTask: Task<Void, Never>?

  func present(
    status: MicrophoneStatus,
    intent: MicrophoneTransitionIntent,
    preferences: AppPreferences
  ) {
    guard preferences.showOverlay || status.state == .operationFailed else { return }
    dismissalTask?.cancel()

    let presentation = OverlayPresentation(
      status: status,
      intent: intent,
      detailedErrors: preferences.showDetailedErrorOverlays
    )
    let view = OverlayView(presentation: presentation)
    let panel = NonactivatingPanel(
      contentRect: NSRect(
        x: 0, y: 0, width: 340, height: presentation.isFailure ? 164 : 128),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    panel.level = .statusBar
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.contentViewController = NSHostingController(rootView: view)
    panel.setAccessibilityLabel(presentation.accessibilityLabel)

    let controller = NSWindowController(window: panel)
    windowController?.close()
    windowController = controller
    position(panel)
    panel.orderFrontRegardless()

    if preferences.playFeedbackSounds && !presentation.isFailure {
      let name: NSSound.Name = status.state.isVerifiedMuted ? "Tink" : "Pop"
      NSSound(named: name)?.play()
    }

    let delay: Duration = presentation.isFailure ? .seconds(5) : .milliseconds(1450)
    dismissalTask = Task { [weak self, weak panel] in
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        panel?.orderOut(nil)
      } else {
        await NSAnimationContext.runAnimationGroup { context in
          context.duration = 0.18
          panel?.animator().alphaValue = 0
        }
        try? await Task.sleep(for: .milliseconds(200))
        panel?.orderOut(nil)
      }
      self?.windowController = nil
    }
  }

  private func position(_ panel: NSPanel) {
    let point = NSEvent.mouseLocation
    let screen =
      NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) })
      ?? NSApp.keyWindow?.screen
      ?? NSScreen.main
    guard let screen else { return }
    let origin = OverlayPlacement.centeredOrigin(
      panelSize: panel.frame.size,
      screenFrame: screen.frame,
      visibleFrame: screen.visibleFrame,
      safeAreaTop: screen.safeAreaInsets.top
    )
    panel.setFrameOrigin(origin)
  }
}

private final class NonactivatingPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

struct OverlayView: View {
  let presentation: OverlayPresentation

  var body: some View {
    HStack(spacing: 0) {
      Rectangle()
        .fill(presentation.tone.color)
        .frame(width: 6)

      HStack(spacing: 16) {
        ZStack {
          RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(presentation.tone.color.opacity(0.16))
          Image(systemName: presentation.systemImage)
            .font(.system(size: 28, weight: .bold))
            .foregroundStyle(presentation.tone.color)
            .symbolRenderingMode(.hierarchical)
        }
        .frame(width: 58, height: 58)

        VStack(alignment: .leading, spacing: 6) {
          Text(presentation.headline)
            .font(.system(size: 23, weight: .black, design: .rounded))
            .tracking(0.5)
            .foregroundStyle(.white)
            .lineLimit(1)

          Text(presentation.deviceName)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white.opacity(0.68))
            .lineLimit(1)

          Text(presentation.verification)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .tracking(0.15)
            .foregroundStyle(presentation.tone.color)
            .lineLimit(1)

          if let detail = presentation.detail {
            Text(detail)
              .font(.system(size: 11, weight: .regular))
              .foregroundStyle(.white.opacity(0.72))
              .lineLimit(4)
          }
        }

        Spacer(minLength: 0)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 16)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(red: 0.075, green: 0.082, blue: 0.095).opacity(0.97))
    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 22, style: .continuous)
        .stroke(presentation.tone.color.opacity(0.30), lineWidth: 1)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(presentation.accessibilityLabel)
  }
}
