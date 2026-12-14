import Foundation

enum ParagraphStyle: Equatable {
  case title
  case heading
  case subheading
  case blockQuote
}

enum InlineStyle: Equatable {
  case bold
  case italic
  case strikethrough
}

enum MarkdownAction: Equatable {
  /// Remove `markerLength` characters at the line start, then apply a paragraph style.
  case paragraph(ParagraphStyle, markerLength: Int)
  /// The line is exactly "```": remove it and toggle the Monostyled paragraph style.
  case toggleCodeBlock
  /// The last `matchLength` characters are `marker + inner + marker`; replace them with `inner` and style it.
  case inline(InlineStyle, matchLength: Int, inner: String)
}

enum MarkdownRules {
  private static let inlinePatterns: [(NSRegularExpression, InlineStyle)] = [
    (try! NSRegularExpression(pattern: #"(?<![*\w\\])\*\*([^*\s](?:[^*]*[^*\s])?)\*\*$"#), .bold),
    (try! NSRegularExpression(pattern: #"(?<![_\w\\])__([^_\s](?:[^_]*[^_\s])?)__$"#), .bold),
    (try! NSRegularExpression(pattern: #"(?<![*\w\\])\*([^*\s](?:[^*]*[^*\s])?)\*$"#), .italic),
    (try! NSRegularExpression(pattern: #"(?<![_\w\\])_([^_\s](?:[^_]*[^_\s])?)_$"#), .italic),
    (try! NSRegularExpression(pattern: #"(?<![~\\])~~([^~\s](?:[^~]*[^~\s])?)~~$"#), .strikethrough),
  ]

  /// `linePrefix` is the current line from its start up to the caret, ending with the character just typed.
  static func action(forLinePrefix linePrefix: String) -> MarkdownAction? {
    switch linePrefix {
    case "# ": return .paragraph(.title, markerLength: 2)
    case "## ": return .paragraph(.heading, markerLength: 3)
    case "### ": return .paragraph(.subheading, markerLength: 4)
    case "> ": return .paragraph(.blockQuote, markerLength: 2)
    case "```": return .toggleCodeBlock
    default: break
    }

    guard let last = linePrefix.last, last == "*" || last == "_" || last == "~" else { return nil }
    let ns: NSString = linePrefix as NSString
    let whole: NSRange = NSRange(location: 0, length: ns.length)
    for (regex, style) in inlinePatterns {
      guard let match = regex.firstMatch(in: linePrefix, range: whole) else { continue }
      let inner: String = ns.substring(with: match.range(at: 1))
      return .inline(style, matchLength: match.range.length, inner: inner)
    }
    return nil
  }
}
