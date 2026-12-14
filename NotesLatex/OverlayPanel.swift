import AppKit

/// A click-through, non-activating floating panel that shows one rendered formula.
final class OverlayPanel: NSPanel {
  private let padding: CGFloat = 8
  private let gap: CGFloat = 8
  private let imageView: NSImageView = NSImageView()
  private let glass: NSGlassEffectView = NSGlassEffectView()

  init() {
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    isFloatingPanel = true
    level = .floating
    ignoresMouseEvents = true
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

    imageView.imageScaling = .scaleNone
    imageView.imageAlignment = .alignCenter
    glass.cornerRadius = 10
    glass.contentView = imageView
    contentView = glass
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  /// Shows `image` beside `axRect` (Accessibility coordinates: top-left origin on the primary screen).
  func show(image: NSImage, nextTo axRect: CGRect) {
    let size: CGSize = CGSize(width: ceil(image.size.width) + padding * 2, height: ceil(image.size.height) + padding * 2)
    let primaryHeight: CGFloat = NSScreen.screens.first?.frame.height ?? 0
    let target: CGRect = CGRect(x: axRect.minX, y: primaryHeight - axRect.maxY, width: axRect.width, height: axRect.height)
    let screen: NSScreen? = NSScreen.screens.first { $0.frame.intersects(target) } ?? NSScreen.main
    let visible: CGRect = screen?.visibleFrame ?? CGRect(origin: .zero, size: CGSize(width: 10_000, height: 10_000))

    var origin: CGPoint = CGPoint(x: target.maxX + gap, y: target.midY - size.height / 2)
    if origin.x + size.width > visible.maxX {
      // Not enough room on the right: place it below the expression.
      origin = CGPoint(x: target.minX, y: target.minY - gap - size.height)
      if origin.y < visible.minY {
        origin.y = target.maxY + gap
      }
    }
    origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
    origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)

    imageView.image = image
    setFrame(CGRect(origin: origin, size: size), display: true)
    if !isVisible {
      orderFrontRegardless()
    }
  }

  func hide() {
    if isVisible {
      orderOut(nil)
    }
  }
}
