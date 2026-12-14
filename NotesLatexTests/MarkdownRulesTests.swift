import Testing
@testable import NotesLatex

struct MarkdownRulesTests {
  @Test func paragraphMarkers() {
    #expect(MarkdownRules.action(forLinePrefix: "# ") == .paragraph(.title, markerLength: 2))
    #expect(MarkdownRules.action(forLinePrefix: "## ") == .paragraph(.heading, markerLength: 3))
    #expect(MarkdownRules.action(forLinePrefix: "### ") == .paragraph(.subheading, markerLength: 4))
    #expect(MarkdownRules.action(forLinePrefix: "> ") == .paragraph(.blockQuote, markerLength: 2))
    #expect(MarkdownRules.action(forLinePrefix: "```") == .toggleCodeBlock)
    #expect(MarkdownRules.action(forLinePrefix: "a # ") == nil)
    #expect(MarkdownRules.action(forLinePrefix: "#### ") == nil)
  }

  @Test func bold() {
    #expect(MarkdownRules.action(forLinePrefix: "hello **big word**") == .inline(.bold, matchLength: 12, inner: "big word"))
    #expect(MarkdownRules.action(forLinePrefix: "__x__") == .inline(.bold, matchLength: 5, inner: "x"))
  }

  @Test func boldInProgressIsNotItalic() {
    #expect(MarkdownRules.action(forLinePrefix: "**bold*") == nil)
  }

  @Test func italicAndStrike() {
    #expect(MarkdownRules.action(forLinePrefix: "an *idea*") == .inline(.italic, matchLength: 6, inner: "idea"))
    #expect(MarkdownRules.action(forLinePrefix: "an _idea_") == .inline(.italic, matchLength: 6, inner: "idea"))
    #expect(MarkdownRules.action(forLinePrefix: "~~old~~") == .inline(.strikethrough, matchLength: 7, inner: "old"))
  }

  @Test func ignoresNonEmphasis() {
    #expect(MarkdownRules.action(forLinePrefix: "2*3*") == nil)
    #expect(MarkdownRules.action(forLinePrefix: "snake_case_") == nil)
    #expect(MarkdownRules.action(forLinePrefix: "a * b *") == nil)
    #expect(MarkdownRules.action(forLinePrefix: "\\*x*") == nil)
  }
}
