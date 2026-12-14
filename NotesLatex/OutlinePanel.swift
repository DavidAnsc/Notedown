import AppKit
import SwiftUI

@Observable
final class OutlineModel {
  var noteTitle: OutlineItem?
  var items: [OutlineItem] = []
  var currentID: Int?
  /// Folded titles, keyed by level and text so folds survive re-reads while typing and switching notes.
  var collapsedKeys: Set<String> = []
  var onSelect: (OutlineItem) -> Void = { _ in }
  var onLayoutChange: () -> Void = {}

  private func key(_ item: OutlineItem) -> String {
    "\(item.level)|\(item.title)"
  }

  func hasChildren(_ item: OutlineItem) -> Bool {
    guard item.id + 1 < items.count else { return false }
    return items[item.id + 1].level > item.level
  }

  func isCollapsed(_ item: OutlineItem) -> Bool {
    collapsedKeys.contains(key(item))
  }

  var isAnyCollapsed: Bool {
    items.contains { hasChildren($0) && isCollapsed($0) }
  }

  var isAnyFoldable: Bool {
    items.contains { hasChildren($0) }
  }

  /// Items not hidden inside a folded parent.
  var visibleItems: [OutlineItem] {
    var result: [OutlineItem] = []
    var hiddenBelow: Int?
    for item in items {
      if let hiddenBelow, item.level > hiddenBelow {
        continue
      }
      hiddenBelow = nil
      result.append(item)
      if hasChildren(item), isCollapsed(item) {
        hiddenBelow = item.level
      }
    }
    return result
  }

  /// Whether `item` opens a new top-level section after an earlier one, so it gets space above it.
  func startsSection(_ item: OutlineItem) -> Bool {
    item.level == 0 && item.id > 0
  }

  /// Parents of the current title, nearest first.
  var currentAncestorIDs: [Int] {
    guard let currentID, currentID < items.count else { return [] }
    var level: Int = items[currentID].level
    var result: [Int] = []
    for item in items[..<currentID].reversed() where item.level < level {
      result.append(item.id)
      level = item.level
    }
    return result
  }

  /// The current title, or its nearest visible parent when it is folded away.
  var highlightedID: Int? {
    guard let currentID else { return nil }
    let visibleIDs: Set<Int> = Set(visibleItems.map(\.id))
    if visibleIDs.contains(currentID) {
      return currentID
    }
    return currentAncestorIDs.first { visibleIDs.contains($0) }
  }

  func toggle(_ item: OutlineItem) {
    if isCollapsed(item) {
      collapsedKeys.remove(key(item))
    } else {
      collapsedKeys.insert(key(item))
    }
    onLayoutChange()
  }

  /// Folds or unfolds every title on the same level as `item`.
  func toggleLevel(of item: OutlineItem) {
    let collapse: Bool = !isCollapsed(item)
    for other in items where other.level == item.level && hasChildren(other) {
      if collapse {
        collapsedKeys.insert(key(other))
      } else {
        collapsedKeys.remove(key(other))
      }
    }
    onLayoutChange()
  }

  func collapseAll() {
    for item in items where hasChildren(item) {
      collapsedKeys.insert(key(item))
    }
    onLayoutChange()
  }

  func expandAll() {
    for item in items {
      collapsedKeys.remove(key(item))
    }
    onLayoutChange()
  }
}

struct OutlineView: View {
  let model: OutlineModel

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 6) {
        if let noteTitle = model.noteTitle {
          Button {
            model.onSelect(noteTitle)
          } label: {
            Text(noteTitle.title)
              .font(.system(size: 12, weight: .bold))
              .foregroundStyle(.primary)
              .lineLimit(1)
              .truncationMode(.tail)
              .frame(maxWidth: .infinity, alignment: .leading)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .help(noteTitle.title)
        } else {
          Text("Outline")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
          Spacer()
        }
        if model.isAnyFoldable {
          headerButton("rectangle.compress.vertical", help: "Collapse all") {
            model.collapseAll()
          }
          headerButton("rectangle.expand.vertical", help: "Expand all") {
            model.expandAll()
          }
          .disabled(!model.isAnyCollapsed)
        }
      }
      .padding(.horizontal, 8)
      .frame(height: OutlinePanel.headerHeight)
      Divider()
        .padding(.horizontal, 8)
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(model.visibleItems) { item in
              OutlineRow(item: item, model: model)
                .padding(.top, model.startsSection(item) ? OutlinePanel.sectionGap : 0)
                .id(item.id)
            }
          }
          .padding(.horizontal, 4)
        }
        .onChange(of: model.highlightedID) { _, newID in
          if let newID {
            proxy.scrollTo(newID)
          }
        }
      }
    }
    .padding(.vertical, 8)
  }

  private func headerButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 11, weight: .medium))
        .frame(width: 18, height: 18)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .foregroundStyle(.secondary)
    .help(help)
  }
}

private struct OutlineRow: View {
  let item: OutlineItem
  let model: OutlineModel
  private let chevronWidth: CGFloat = 14

  @State private var isHovered: Bool = false

  var body: some View {
    let isHighlighted: Bool = item.id == model.highlightedID
    let isAncestor: Bool = model.currentAncestorIDs.contains(item.id)
    let isCollapsed: Bool = model.isCollapsed(item)

    HStack(spacing: 0) {
      // One guide line per enclosing level, centered under the parent's chevron.
      ForEach(0..<item.level, id: \.self) { _ in
        Rectangle()
          .fill(.tertiary)
          .frame(width: 1)
          .frame(width: chevronWidth)
      }
      if model.hasChildren(item) {
        Button {
          if NSEvent.modifierFlags.contains(.option) {
            model.toggleLevel(of: item)
          } else {
            model.toggle(item)
          }
        } label: {
          Image(systemName: "chevron.right")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.secondary)
            .rotationEffect(.degrees(isCollapsed ? 0 : 90))
            .animation(.easeOut(duration: 0.15), value: isCollapsed)
            .frame(width: chevronWidth, height: OutlinePanel.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Fold (⌥-click folds the whole level)")
      } else {
        Color.clear.frame(width: chevronWidth)
      }
      Button {
        model.onSelect(item)
      } label: {
        HStack(spacing: 4) {
          Text(item.title)
            .font(.system(size: item.level == 0 ? 13 : 12, weight: weight(isHighlighted: isHighlighted, isAncestor: isAncestor)))
            .foregroundStyle(color(isHighlighted: isHighlighted))
            .lineLimit(1)
            .truncationMode(.tail)
          Spacer(minLength: 0)
          if isCollapsed, model.hasChildren(item) {
            Text("\(hiddenCount)")
              .font(.system(size: 10, weight: .medium).monospacedDigit())
              .foregroundStyle(.tertiary)
          }
        }
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: OutlinePanel.rowHeight)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help(item.title)
    }
    .padding(.leading, 2)
    .background {
      RoundedRectangle(cornerRadius: 6)
        .fill(isHighlighted ? AnyShapeStyle(Color.accentColor.opacity(0.15)) : (isHovered ? AnyShapeStyle(.quaternary) : AnyShapeStyle(Color.clear)))
    }
    .onHover { hovering in
      isHovered = hovering
    }
  }

  /// Number of titles folded away under this one.
  private var hiddenCount: Int {
    model.items.dropFirst(item.id + 1).prefix { $0.level > item.level }.count
  }

  private func weight(isHighlighted: Bool, isAncestor: Bool) -> Font.Weight {
    if item.level == 0 || isHighlighted {
      return .semibold
    }
    if isAncestor {
      return .medium
    }
    return .regular
  }

  private func color(isHighlighted: Bool) -> Color {
    if isHighlighted {
      return .accentColor
    }
    return item.level >= 2 ? .secondary : .primary
  }
}

/// Hosting view that takes the first click, so rows work while Notes stays the active app.
private final class FirstMouseHostingView: NSHostingView<OutlineView> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A non-activating floating panel listing the Title paragraphs of the current note.
final class OutlinePanel: NSPanel {
  static let rowHeight: CGFloat = 24
  static let headerHeight: CGFloat = 20
  static let sectionGap: CGFloat = 6
  private let width: CGFloat = 220
  private let gap: CGFloat = 8
  private let topInset: CGFloat = 52
  private let glass: NSGlassEffectView = NSGlassEffectView()
  let model: OutlineModel = OutlineModel()
  private var lastWindow: CGRect?

  init() {
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    isFloatingPanel = true
    level = .floating
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]

    glass.cornerRadius = 12
    glass.contentView = FirstMouseHostingView(rootView: OutlineView(model: model))
    contentView = glass

    model.onLayoutChange = { [weak self] in
      guard let self, let lastWindow = self.lastWindow, self.isVisible else { return }
      self.layout(beside: lastWindow)
    }
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  /// Shows the outline beside the Notes window `axWindow` (Accessibility coordinates: top-left origin on the primary screen).
  func show(noteTitle: OutlineItem?, items: [OutlineItem], currentID: Int?, beside axWindow: CGRect) {
    if model.noteTitle != noteTitle {
      model.noteTitle = noteTitle
    }
    if model.items != items {
      model.items = items
    }
    if model.currentID != currentID {
      model.currentID = currentID
    }
    lastWindow = axWindow
    layout(beside: axWindow)
  }

  /// Sizes the panel to the visible rows and places it beside the Notes window.
  private func layout(beside axWindow: CGRect) {
    let primaryHeight: CGFloat = NSScreen.screens.first?.frame.height ?? 0
    let window: CGRect = CGRect(x: axWindow.minX, y: primaryHeight - axWindow.maxY, width: axWindow.width, height: axWindow.height)
    let screen: NSScreen? = NSScreen.screens.first { $0.frame.intersects(window) } ?? NSScreen.main
    let visible: CGRect = screen?.visibleFrame ?? CGRect(origin: .zero, size: CGSize(width: 10_000, height: 10_000))

    let rows: [OutlineItem] = model.visibleItems
    let sectionCount: Int = rows.filter { model.startsSection($0) }.count
    // Vertical padding, header, divider and stack spacing, then the rows and the gaps between sections.
    let contentHeight: CGFloat = 16 + OutlinePanel.headerHeight + 9 + CGFloat(rows.count) * OutlinePanel.rowHeight + CGFloat(sectionCount) * OutlinePanel.sectionGap
    let height: CGFloat = min(contentHeight, max(window.height - topInset - gap, OutlinePanel.rowHeight * 3))
    let top: CGFloat = window.maxY - topInset

    // Prefer the space right of the window, then left of it, then inside its right edge.
    var x: CGFloat = window.maxX + gap
    if x + width > visible.maxX {
      x = window.minX - gap - width
      if x < visible.minX {
        x = window.maxX - width - gap
      }
    }
    var origin: CGPoint = CGPoint(x: x, y: top - height)
    origin.y = min(max(origin.y, visible.minY), visible.maxY - height)

    let frame: CGRect = CGRect(origin: origin, size: CGSize(width: width, height: height))
    if self.frame != frame {
      setFrame(frame, display: true)
    }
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
