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

  /// The single most useful token of the verification wording, shown beside the
  /// headline. A verified result needs only the claim itself; an unverified one
  /// needs the qualifier that says the microphone may still be live or muted,
  /// because that is the part the user must act on. States whose headline
  /// already carries the whole meaning get no badge rather than a restatement.
  /// `verification` remains complete for the accessibility announcement.
  var badgeText: String? {
    let parts = verification.components(separatedBy: " · ")
    guard isFailure else { return parts.first }
    guard parts.count > 1, let qualifier = parts.last else { return nil }
    return qualifier
  }

  /// A verified result is a glyph alone: green microphone for live, red
  /// crossed-out microphone for muted. The shape and colour say it faster than
  /// a sentence can be read in the second and a half the overlay is on screen.
  /// A failure keeps its wording, because "the mute did not take" has no
  /// icon-only equivalent and silence there would be the false safety the
  /// product exists to prevent.
  var panelSize: CGSize {
    isFailure ? CGSize(width: 396, height: 124) : CGSize(width: 124, height: 124)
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
      contentRect: NSRect(origin: .zero, size: presentation.panelSize),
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
    // Host the content directly and set the size explicitly. Assigning
    // contentViewController lets AppKit resize the window to the SwiftUI
    // fitting size, which silently discarded the requested geometry and left
    // the panel too narrow to show its own message.
    let hostingView = NSHostingView(rootView: view)
    hostingView.frame = NSRect(origin: .zero, size: presentation.panelSize)
    panel.contentView = hostingView
    panel.setContentSize(presentation.panelSize)
    panel.setAccessibilityLabel(presentation.accessibilityLabel)

    let controller = NSWindowController(window: panel)
    windowController?.close()
    windowController = controller
    position(panel)
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    present(panel, animated: !reduceMotion)

    if preferences.playFeedbackSounds && !presentation.isFailure {
      let name: NSSound.Name = status.state.isVerifiedMuted ? "Tink" : "Pop"
      NSSound(named: name)?.play()
    }

    let delay: Duration = presentation.isFailure ? .seconds(5) : .milliseconds(1450)
    dismissalTask = Task { [weak self, weak panel] in
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled, let panel else { return }
      if reduceMotion {
        panel.orderOut(nil)
      } else {
        Self.startDismissAnimation(panel)
        try? await Task.sleep(for: .milliseconds(210))
        panel.orderOut(nil)
      }
      self?.windowController = nil
    }
  }

  /// Rises into place instead of appearing abruptly. The offset is small and
  /// the curve decelerates, so the movement reads as the state settling rather
  /// than as an animation competing for attention.
  private static let entranceOffset: CGFloat = 14

  /// Deliberately synchronous. In an async context the compiler resolves
  /// `runAnimationGroup` to the `@escaping`, nonisolated async overload, and
  /// sending this main-actor closure across that boundary is a data race under
  /// strict concurrency. From a synchronous body only the non-escaping overload
  /// is viable, so the animation stays on the main actor. The caller awaits the
  /// duration itself rather than the animation's completion handler.
  private static func startDismissAnimation(_ panel: NSPanel) {
    var settled = panel.frame
    settled.origin.y -= entranceOffset * 0.5
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.20
      context.timingFunction = CAMediaTimingFunction(name: .easeIn)
      panel.animator().alphaValue = 0
      panel.animator().setFrame(settled, display: true)
    }
  }

  private func present(_ panel: NSPanel, animated: Bool) {
    guard animated else {
      panel.alphaValue = 1
      panel.orderFrontRegardless()
      return
    }
    let settled = panel.frame
    panel.alphaValue = 0
    panel.setFrameOrigin(CGPoint(x: settled.origin.x, y: settled.origin.y - Self.entranceOffset))
    panel.orderFrontRegardless()
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.26
      context.timingFunction = CAMediaTimingFunction(controlPoints: 0.17, 0.89, 0.32, 1.0)
      panel.animator().alphaValue = 1
      panel.animator().setFrame(settled, display: true)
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

  private var cornerRadius: CGFloat { presentation.isFailure ? 20 : 30 }

  var body: some View {
    Group {
      if presentation.isFailure {
        explainedState
      } else {
        verifiedState
      }
    }
    .background(
      LinearGradient(
        colors: [
          presentation.tone.color.opacity(0.12),
          presentation.tone.color.opacity(0.02),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      )
    )
    .background(HUDBackground(cornerRadius: cornerRadius))
    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        .strokeBorder(presentation.tone.color.opacity(0.26), lineWidth: 1)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(presentation.accessibilityLabel)
  }

  /// Nothing but the glyph. The accessibility label above still carries the
  /// full state, verification, and device name for VoiceOver.
  private var verifiedState: some View {
    Image(systemName: presentation.systemImage)
      .font(.system(size: 52, weight: .semibold))
      .foregroundStyle(presentation.tone.color)
      // Monochrome, not hierarchical: hierarchical rendering fades the
      // microphone body and leaves only the slash at full strength, so the
      // muted glyph read as weaker than the live one instead of its equal.
      .symbolRenderingMode(.monochrome)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var explainedState: some View {
    HStack(spacing: 13) {
      glyph

      VStack(alignment: .leading, spacing: 3) {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
          Text(presentation.headline)
            .font(.system(size: 16, weight: .semibold))
            .tracking(0.7)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .layoutPriority(1)

          if let badge = presentation.badgeText {
            Text(badge)
              .font(.system(size: 9, weight: .heavy))
              .tracking(0.4)
              .foregroundStyle(presentation.tone.color)
              .padding(.horizontal, 6)
              .padding(.vertical, 2)
              .background(
                Capsule(style: .continuous).fill(presentation.tone.color.opacity(0.16))
              )
              .lineLimit(1)
              .fixedSize()
          }
        }

        Text(presentation.deviceName)
          .font(.system(size: 12))
          .foregroundStyle(.secondary)
          .lineLimit(1)

        if let detail = presentation.detail {
          Text(detail)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 1)
        }
      }

      Spacer(minLength: 0)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 13)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private var glyph: some View {
    ZStack {
      Circle().fill(presentation.tone.color.opacity(0.16))
      Circle().strokeBorder(presentation.tone.color.opacity(0.32), lineWidth: 1)
      Image(systemName: presentation.systemImage)
        .font(.system(size: 19, weight: .semibold))
        .foregroundStyle(presentation.tone.color)
        .symbolRenderingMode(.hierarchical)
    }
    .frame(width: 42, height: 42)
  }
}

/// The system HUD material, so the overlay sits in the desktop the way the
/// volume and brightness indicators do instead of as an opaque slab. Corner
/// masking happens on the layer because behind-window blending ignores a
/// SwiftUI clip shape.
private struct HUDBackground: NSViewRepresentable {
  let cornerRadius: CGFloat

  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.material = .hudWindow
    view.blendingMode = .behindWindow
    view.state = .active
    view.wantsLayer = true
    view.layer?.cornerCurve = .continuous
    view.layer?.masksToBounds = true
    view.layer?.cornerRadius = cornerRadius
    return view
  }

  func updateNSView(_ view: NSVisualEffectView, context: Context) {
    view.layer?.cornerRadius = cornerRadius
  }
}
