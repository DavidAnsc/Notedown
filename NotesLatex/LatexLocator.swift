import Foundation

struct LatexMatch: Equatable {
  let range: NSRange
  let latex: String
  let isDisplay: Bool
}

enum LatexLocator {
  private enum Delimiter {
    case dollar
    case doubleDollar
    case paren
    case bracket

    var isDisplay: Bool {
      self == .doubleDollar || self == .bracket
    }

    var allowsNewlines: Bool {
      isDisplay
    }
  }

  private static let backslash: unichar = 0x5C
  private static let dollar: unichar = 0x24
  private static let openParen: unichar = 0x28
  private static let closeParen: unichar = 0x29
  private static let openBracket: unichar = 0x5B
  private static let closeBracket: unichar = 0x5D

  /// Finds the LaTeX expression whose range (delimiters included) contains `caret`.
  /// `text` is a window of the note; if it doesn't start at the note's beginning,
  /// scanning starts at the first line break so `$` pairing stays correct.
  static func enclosingExpression(in text: NSString, caret: Int, startsAtTextBeginning: Bool = true) -> LatexMatch? {
    let length: Int = text.length
    guard caret >= 0, caret <= length else { return nil }

    var i: Int = 0
    if !startsAtTextBeginning {
      while i < length && !isNewline(text.character(at: i)) {
        i += 1
      }
      if i >= caret { return nil }
    }

    var open: Delimiter? = nil
    var openStart: Int = 0
    var contentStart: Int = 0

    func char(_ index: Int) -> unichar? {
      index >= 0 && index < length ? text.character(at: index) : nil
    }

    while i < length {
      let c: unichar = text.character(at: i)

      // Nothing opened at or before the caret can contain it any more.
      if open == nil && i > caret { return nil }

      if isNewline(c) {
        if let current = open, !current.allowsNewlines {
          open = nil
        }
        i += 1
        continue
      }

      if c == backslash {
        let next: unichar? = char(i + 1)
        if open == nil && (next == openParen || next == openBracket) {
          open = next == openParen ? .paren : .bracket
          openStart = i
          contentStart = i + 2
        } else if (open == .paren && next == closeParen) || (open == .bracket && next == closeBracket) {
          if let match = finish(text, openStart: openStart, contentStart: contentStart, contentEnd: i, end: i + 2, delimiter: open!, caret: caret) {
            return match
          }
          open = nil
        }
        // Skip escaped characters and command starts (also handles `\$`).
        i += 2
        continue
      }

      if c == dollar {
        let isDouble: Bool = char(i + 1) == dollar
        switch open {
        case nil:
          if isDouble {
            open = .doubleDollar
            openStart = i
            contentStart = i + 2
            i += 2
            continue
          }
          // Pandoc rule: an opening `$` must be followed by a non-space.
          if let next = char(i + 1), !isWhitespace(next) {
            open = .dollar
            openStart = i
            contentStart = i + 1
          }
          i += 1
          continue
        case .doubleDollar:
          if isDouble {
            if let match = finish(text, openStart: openStart, contentStart: contentStart, contentEnd: i, end: i + 2, delimiter: .doubleDollar, caret: caret) {
              return match
            }
            open = nil
            i += 2
            continue
          }
          i += 1
          continue
        case .dollar:
          // Pandoc rule: a closing `$` follows a non-space and isn't followed by a digit.
          let previous: unichar? = char(i - 1)
          let next: unichar? = char(i + 1)
          let closes: Bool = previous.map { !isWhitespace($0) } ?? false && !(next.map(isDigit) ?? false)
          if closes {
            if let match = finish(text, openStart: openStart, contentStart: contentStart, contentEnd: i, end: i + 1, delimiter: .dollar, caret: caret) {
              return match
            }
            open = nil
          }
          i += 1
          continue
        default:
          i += 1
          continue
        }
      }

      i += 1
    }
    return nil
  }

  private static func finish(_ text: NSString, openStart: Int, contentStart: Int, contentEnd: Int, end: Int, delimiter: Delimiter, caret: Int) -> LatexMatch? {
    guard caret >= openStart, caret <= end else { return nil }
    let latex: String = text.substring(with: NSRange(location: contentStart, length: contentEnd - contentStart))
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !latex.isEmpty else { return nil }
    return LatexMatch(range: NSRange(location: openStart, length: end - openStart), latex: latex, isDisplay: delimiter.isDisplay)
  }

  private static func isNewline(_ c: unichar) -> Bool {
    c == 0x0A || c == 0x0D || c == 0x2028 || c == 0x2029
  }

  private static func isWhitespace(_ c: unichar) -> Bool {
    c == 0x20 || c == 0x09 || c == 0xA0 || isNewline(c)
  }

  private static func isDigit(_ c: unichar) -> Bool {
    c >= 0x30 && c <= 0x39
  }
}
