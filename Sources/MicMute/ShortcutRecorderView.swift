import AppKit
import MicMuteCore
import SwiftUI

struct ShortcutRecorderView: NSViewRepresentable {
  let shortcut: MicMuteCore.KeyboardShortcut
  let accessibilityLabel: String
  let onCapture: (MicMuteCore.KeyboardShortcut) -> Void

  func makeNSView(context: Context) -> RecorderView {
    let view = RecorderView()
    view.shortcut = shortcut
    view.captureHandler = onCapture
    view.setAccessibilityElement(true)
    view.setAccessibilityRole(.button)
    view.setAccessibilityLabel(accessibilityLabel)
    view.setAccessibilityValue(shortcut.displayName)
    view.setAccessibilityHelp(
      "Click, then press a key with Command, Option, Control, or Shift. Press Escape to cancel."
    )
    return view
  }

  func updateNSView(_ nsView: RecorderView, context: Context) {
    nsView.shortcut = shortcut
    nsView.captureHandler = onCapture
    nsView.setAccessibilityLabel(accessibilityLabel)
    nsView.setAccessibilityValue(shortcut.displayName)
    nsView.needsDisplay = true
  }

  func sizeThatFits(
    _ proposal: ProposedViewSize,
    nsView: RecorderView,
    context: Context
  ) -> CGSize? {
    CGSize(width: 154, height: 30)
  }
}

final class RecorderView: NSView {
  var shortcut = MicMuteCore.KeyboardShortcut.defaultToggle
  var captureHandler: ((MicMuteCore.KeyboardShortcut) -> Void)?
  private var recording = false

  override var acceptsFirstResponder: Bool { true }
  override var intrinsicContentSize: NSSize { NSSize(width: 154, height: 30) }
  override func becomeFirstResponder() -> Bool {
    needsDisplay = true
    return true
  }
  override func resignFirstResponder() -> Bool {
    recording = false
    needsDisplay = true
    return true
  }

  override func mouseDown(with event: NSEvent) {
    recording = true
    window?.makeFirstResponder(self)
    needsDisplay = true
  }

  override func keyDown(with event: NSEvent) {
    if !recording {
      if event.keyCode == 36 || event.keyCode == 49,
        event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
      {
        recording = true
        needsDisplay = true
      } else {
        super.keyDown(with: event)
      }
      return
    }
    _ = capture(event)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    guard recording else { return super.performKeyEquivalent(with: event) }
    return capture(event)
  }

  private func capture(_ event: NSEvent) -> Bool {
    if event.keyCode == 53 {
      window?.makeFirstResponder(nil)
      return true
    }
    let modifiers = ShortcutModifiers(
      rawValue: (event.modifierFlags.contains(.command) ? ShortcutModifiers.command.rawValue : 0)
        | (event.modifierFlags.contains(.control) ? ShortcutModifiers.control.rawValue : 0)
        | (event.modifierFlags.contains(.option) ? ShortcutModifiers.option.rawValue : 0)
        | (event.modifierFlags.contains(.shift) ? ShortcutModifiers.shift.rawValue : 0)
    )
    captureHandler?(MicMuteCore.KeyboardShortcut(keyCode: event.keyCode, modifiers: modifiers))
    window?.makeFirstResponder(nil)
    return true
  }

  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
    let path = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
    (recording
      ? NSColor.controlAccentColor.withAlphaComponent(0.14) : NSColor.controlBackgroundColor)
      .setFill()
    path.fill()
    let focused = window?.firstResponder === self
    (recording || focused ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
    path.lineWidth = recording || focused ? 2 : 1
    path.stroke()

    let text = recording ? "Press shortcut…" : shortcut.displayName
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 13, weight: .medium),
      .foregroundColor: recording ? NSColor.controlAccentColor : NSColor.labelColor,
    ]
    let size = text.size(withAttributes: attributes)
    text.draw(
      at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
      withAttributes: attributes
    )
  }

  override func accessibilityRole() -> NSAccessibility.Role? { .button }
  override func accessibilityValue() -> Any? { shortcut.displayName }
  override func accessibilityHelp() -> String? {
    "Click, then press a key with Command, Option, Control, or Shift."
  }
  override func accessibilityPerformPress() -> Bool {
    recording = true
    window?.makeFirstResponder(self)
    needsDisplay = true
    return true
  }
}
