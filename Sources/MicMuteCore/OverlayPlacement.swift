import Foundation

public enum OverlayPlacement {
  /// Keeps feedback unmistakably visible in the center of the chosen display,
  /// clamped to the intersection of its physical, visible, and hardware-safe bounds.
  public static func centeredOrigin(
    panelSize: CGSize,
    screenFrame: CGRect,
    visibleFrame: CGRect,
    safeAreaTop: CGFloat,
    margin: CGFloat = 24
  ) -> CGPoint {
    let safeMargin = max(0, margin)
    let intersected = visibleFrame.intersection(screenFrame)
    var usableFrame = intersected.isNull || intersected.isEmpty ? screenFrame : intersected
    let hardwareSafeTop = screenFrame.maxY - max(0, safeAreaTop)
    usableFrame.size.height = max(0, min(usableFrame.maxY, hardwareSafeTop) - usableFrame.minY)

    let minimumX = usableFrame.minX + safeMargin
    let maximumX = usableFrame.maxX - safeMargin - panelSize.width
    let preferredX = usableFrame.midX - panelSize.width / 2
    let x = minimumX <= maximumX ? min(max(preferredX, minimumX), maximumX) : preferredX

    let minimumY = usableFrame.minY + safeMargin
    let maximumY = usableFrame.maxY - safeMargin - panelSize.height
    let preferredY = usableFrame.midY - panelSize.height / 2
    let y = minimumY <= maximumY ? min(max(preferredY, minimumY), maximumY) : preferredY

    return CGPoint(x: x.rounded(), y: y.rounded())
  }
}
