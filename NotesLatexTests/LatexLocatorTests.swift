import Foundation
import Testing
@testable import NotesLatex

struct LatexLocatorTests {
  private func match(_ text: String, caretAfter marker: String, startsAtTextBeginning: Bool = true) -> LatexMatch? {
    let ns: NSString = text as NSString
    let caret: Int = ns.range(of: marker).location + (marker as NSString).length
    return LatexLocator.enclosingExpression(in: ns, caret: caret, startsAtTextBeginning: startsAtTextBeginning)
  }

  @Test func inlineDollar() {
    let result: LatexMatch? = match("Area $\\pi r^2$ ok", caretAfter: "\\pi")
    #expect(result?.latex == "\\pi r^2")
    #expect(result?.isDisplay == false)
    #expect(result?.range == NSRange(location: 5, length: 9))
  }

  @Test func caretOnDelimiters() {
    let text: NSString = "a $x$ b"
    #expect(LatexLocator.enclosingExpression(in: text, caret: 2)?.latex == "x")
    #expect(LatexLocator.enclosingExpression(in: text, caret: 5)?.latex == "x")
    #expect(LatexLocator.enclosingExpression(in: text, caret: 6) == nil)
    #expect(LatexLocator.enclosingExpression(in: text, caret: 1) == nil)
  }

  @Test func displayDollar() {
    let result: LatexMatch? = match("x $$\\int_0^1\nx\\,dx$$ y", caretAfter: "\\int")
    #expect(result?.latex == "\\int_0^1\nx\\,dx")
    #expect(result?.isDisplay == true)
  }

  @Test func parenAndBracket() {
    #expect(match("a \\(b^2\\) c", caretAfter: "b^")?.latex == "b^2")
    let bracket: LatexMatch? = match("a \\[\\sum_i i\\] c", caretAfter: "\\sum")
    #expect(bracket?.latex == "\\sum_i i")
    #expect(bracket?.isDisplay == true)
  }

  @Test func secondExpressionOnLine() {
    #expect(match("$a$ and $b+c$", caretAfter: "b+")?.latex == "b+c")
  }

  @Test func escapedDollarIsIgnored() {
    #expect(match("costs \\$5 and $y$", caretAfter: "costs") == nil)
    #expect(match("costs \\$5 and $y$", caretAfter: "$y")?.latex == "y")
  }

  @Test func currencyIsNotMath() {
    #expect(match("from $5 to $10 dollars", caretAfter: "to") == nil)
  }

  @Test func unclosedInlineStopsAtNewline() {
    #expect(match("open $x\nthen $y$", caretAfter: "open $x") == nil)
    #expect(match("open $x\nthen $y$", caretAfter: "$y")?.latex == "y")
  }

  @Test func emptyIsNil() {
    #expect(match("a $$ $$ b", caretAfter: "$$ ") == nil)
  }

  @Test func windowStartingMidTextSkipsFirstLine() {
    // The window starts inside "$a$", so the partial first line is skipped.
    #expect(match("a$ x $b$\n$c$", caretAfter: "$b", startsAtTextBeginning: false) == nil)
    #expect(match("a$ x $b$\n$c$", caretAfter: "$c", startsAtTextBeginning: false)?.latex == "c")
  }

  @Test func objectReplacementCharactersAreSafe() {
    #expect(match("\u{FFFC} $\\alpha$", caretAfter: "\\al")?.latex == "\\alpha")
  }
}
