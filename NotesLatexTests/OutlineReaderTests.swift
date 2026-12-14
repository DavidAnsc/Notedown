import Testing
@testable import NotesLatex

struct OutlineReaderTests {
  private func item(_ id: Int, _ title: String, level: Int, isTitle: Bool = false) -> OutlineItem {
    OutlineItem(id: id, title: title, location: id * 10, level: level, isTitle: isTitle)
  }

  @Test func singleTitleBecomesHeader() {
    let items: [OutlineItem] = [item(0, "Note", level: 0, isTitle: true), item(1, "A", level: 1), item(2, "A1", level: 2), item(3, "B", level: 1)]
    let split: (noteTitle: OutlineItem?, items: [OutlineItem]) = OutlineReader.splitNoteTitle(items)
    #expect(split.noteTitle == items[0])
    #expect(split.items.map(\.title) == ["A", "A1", "B"])
    #expect(split.items.map(\.level) == [0, 1, 0])
    #expect(split.items.map(\.id) == [0, 1, 2])
    #expect(split.items.map(\.location) == [10, 20, 30])
  }

  @Test func severalTitlesStayInList() {
    let items: [OutlineItem] = [item(0, "One", level: 0, isTitle: true), item(1, "A", level: 1), item(2, "Two", level: 0, isTitle: true)]
    let split: (noteTitle: OutlineItem?, items: [OutlineItem]) = OutlineReader.splitNoteTitle(items)
    #expect(split.noteTitle == nil)
    #expect(split.items == items)
  }

  @Test func noTitleStaysInList() {
    let items: [OutlineItem] = [item(0, "A", level: 0), item(1, "A1", level: 1)]
    let split: (noteTitle: OutlineItem?, items: [OutlineItem]) = OutlineReader.splitNoteTitle(items)
    #expect(split.noteTitle == nil)
    #expect(split.items == items)
  }
}
