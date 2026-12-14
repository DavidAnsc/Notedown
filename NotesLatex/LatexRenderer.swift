import AppKit
import SwiftMath

@MainActor
final class LatexRenderer {
  private final class Entry {
    let image: NSImage?

    init(image: NSImage?) {
      self.image = image
    }
  }

  private let cache: NSCache<NSString, Entry> = {
    let cache: NSCache<NSString, Entry> = NSCache<NSString, Entry>()
    cache.countLimit = 500
    return cache
  }()

  /// Returns a rendered image, or nil if the LaTeX doesn't parse (e.g. while still typing).
  /// Failures are cached too, so invalid input isn't parsed again on every caret move.
  func image(for latex: String, isDisplay: Bool, fontSize: CGFloat, appearance: NSAppearance) -> NSImage? {
    let appearanceName: NSAppearance.Name = appearance.bestMatch(from: [.aqua, .darkAqua]) ?? .aqua
    let key: NSString = "\(isDisplay ? "d" : "t")|\(fontSize)|\(appearanceName.rawValue)|\(latex)" as NSString
    if let entry = cache.object(forKey: key) {
      return entry.image
    }

    var color: NSColor = .labelColor
    appearance.performAsCurrentDrawingAppearance {
      color = NSColor(cgColor: NSColor.labelColor.cgColor) ?? .labelColor
    }
    let math: MTMathImage = MTMathImage(
      latex: latex,
      fontSize: fontSize,
      textColor: color,
      labelMode: isDisplay ? .display : .text,
      textAlignment: .left
    )
    let (error, rendered) = math.asImage()
    let image: NSImage? = error == nil ? rendered : nil
    cache.setObject(Entry(image: image), forKey: key)
    return image
  }
}
