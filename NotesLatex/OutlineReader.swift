import Foundation

struct OutlineItem: Equatable, Identifiable {
  let id: Int
  let title: String
  /// Character offset of the title paragraph in the note.
  let location: Int
  /// Depth in the title tree: 0 for top-level titles, 1 for titles nested under them, and so on.
  let level: Int
  /// Whether the paragraph uses the Title style (rather than Heading or Subheading).
  let isTitle: Bool
}

enum OutlineReader {
  private static let styleKey: NSAttributedString.Key = NSAttributedString.Key("AXStyleName")
  private static let outlineStyles: [String] = ["Title", "Heading", "Subheading"]

  /// Collects every paragraph Notes reports with a Title, Heading or Subheading style, e.g. "Heading, Contains paragraphs, Expanded".
  static func titles(in note: NSAttributedString) -> [OutlineItem] {
    let text: NSString = note.string as NSString
    var items: [OutlineItem] = []
    var location: Int = 0
    // Raw style ranks (Title 0, Heading 1, Subheading 2) of the open ancestors of the current paragraph.
    var ancestors: [Int] = []
    while location < text.length {
      let paragraph: NSRange = text.paragraphRange(for: NSRange(location: location, length: 0))
      location = NSMaxRange(paragraph)
      let style: String? = note.attribute(styleKey, at: paragraph.location, effectiveRange: nil) as? String
      let styleName: Substring? = style?.split(separator: ",").first
      guard let styleName, let rank = outlineStyles.firstIndex(of: String(styleName)) else { continue }
      let title: String = text.substring(with: paragraph)
        .replacingOccurrences(of: "\u{FFFC}", with: "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard !title.isEmpty else { continue }
      // Depth follows the actual nesting, so a Subheading right under a Title indents one step, not two.
      while let last = ancestors.last, last >= rank {
        ancestors.removeLast()
      }
      items.append(OutlineItem(id: items.count, title: title, location: paragraph.location, level: ancestors.count, isTitle: rank == 0))
      ancestors.append(rank)
    }
    return items
  }

  /// Splits off the note's name: when a single Title opens the note, it becomes the header and the titles under it move up one level,
  /// so the note's Headings are the top-level sections.
  static func splitNoteTitle(_ items: [OutlineItem]) -> (noteTitle: OutlineItem?, items: [OutlineItem]) {
    guard let first = items.first, first.isTitle, !items.dropFirst().contains(where: { $0.level == 0 }) else {
      return (nil, items)
    }
    let rest: [OutlineItem] = items.dropFirst().enumerated().map { index, item in
      OutlineItem(id: index, title: item.title, location: item.location, level: item.level - 1, isTitle: item.isTitle)
    }
    return (first, rest)
  }
}
