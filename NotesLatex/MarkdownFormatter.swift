import AppKit
import ApplicationServices

/// Turns a detected markdown pattern into real Notes formatting.
/// Inline styles use Notes' Font menu items through Accessibility, which apply immediately.
/// Paragraph styles use Notes' keyboard shortcuts, because those menu items only enable
/// while the menu is open. The shortcuts queue in order with the user's own keystrokes.
@MainActor
final class MarkdownFormatter {
  private var menuCache: [String: AXUIElement] = [:]
  private var menuCachePID: pid_t = 0

  func apply(_ action: MarkdownAction, in textArea: AXUIElement, app: AXUIElement, pid: pid_t, caret: Int, lineStart: Int) {
    switch action {
    case .paragraph(let style, let markerLength):
      guard replace(in: textArea, range: CFRange(location: lineStart, length: markerLength), with: "") else { return }
      setSelection(in: textArea, CFRange(location: lineStart, length: 0))
      switch style {
      case .title: postShortcut(17, [.maskShift, .maskCommand], to: pid)
      case .heading: postShortcut(4, [.maskShift, .maskCommand], to: pid)
      case .subheading: postShortcut(38, [.maskShift, .maskCommand], to: pid)
      case .blockQuote: postShortcut(39, [.maskCommand], to: pid)
      }

    case .toggleCodeBlock:
      let isCode: Bool = styleName(in: textArea, at: lineStart) == "Fixed width"
      guard replace(in: textArea, range: CFRange(location: lineStart, length: 3), with: "") else { return }
      setSelection(in: textArea, CFRange(location: lineStart, length: 0))
      // Shift-Cmd-B is Body, Shift-Cmd-M is Monostyled.
      postShortcut(isCode ? 11 : 46, [.maskShift, .maskCommand], to: pid)

    case .inline(let style, let matchLength, let inner):
      let start: Int = caret - matchLength
      guard start >= 0,
        styleName(in: textArea, at: start) != "Fixed width",
        let item = fontMenuItem(style, app: app, pid: pid)
      else { return }
      let innerLength: Int = (inner as NSString).length
      guard replace(in: textArea, range: CFRange(location: start, length: matchLength), with: inner) else { return }
      setSelection(in: textArea, CFRange(location: start, length: innerLength))
      AXUIElementPerformAction(item, kAXPressAction as CFString)
      // Put the caret after the word and switch the style off again, so new typing is plain.
      // Notes resets typing attributes just after the caret moves, so bold and italic are
      // switched off with their shortcuts, which Notes handles after that reset.
      setSelection(in: textArea, CFRange(location: start + innerLength, length: 0))
      switch style {
      case .bold: postShortcut(11, [.maskCommand], to: pid)
      case .italic: postShortcut(34, [.maskCommand], to: pid)
      case .strikethrough: AXUIElementPerformAction(item, kAXPressAction as CFString)
      }
    }
  }

  // MARK: - Helpers

  private func replace(in element: AXUIElement, range: CFRange, with text: String) -> Bool {
    setSelection(in: element, range)
    return AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, text as CFString) == .success
  }

  private func setSelection(in element: AXUIElement, _ range: CFRange) {
    var mutableRange: CFRange = range
    guard let value = AXValueCreate(.cfRange, &mutableRange) else { return }
    AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value)
  }

  private func styleName(in element: AXUIElement, at location: Int) -> String? {
    var range: CFRange = CFRange(location: location, length: 1)
    guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
    var value: CFTypeRef?
    guard AXUIElementCopyParameterizedAttributeValue(element, kAXAttributedStringForRangeParameterizedAttribute as CFString, parameter, &value) == .success,
      let string = value as? NSAttributedString, string.length > 0
    else { return nil }
    return string.attribute(NSAttributedString.Key("AXStyleName"), at: 0, effectiveRange: nil) as? String
  }

  private func postShortcut(_ keyCode: CGKeyCode, _ flags: CGEventFlags, to pid: pid_t) {
    let source: CGEventSource? = CGEventSource(stateID: .hidSystemState)
    for isDown in [true, false] {
      guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: isDown) else { return }
      event.flags = flags
      event.postToPid(pid)
    }
  }

  /// Finds Format > Font > Bold / Italic / Strikethrough, cached per Notes process.
  private func fontMenuItem(_ style: InlineStyle, app: AXUIElement, pid: pid_t) -> AXUIElement? {
    if menuCachePID != pid {
      menuCache = [:]
      menuCachePID = pid
    }
    let key: String
    switch style {
    case .bold: key = "Bold"
    case .italic: key = "Italic"
    case .strikethrough: key = "Strikethrough"
    }
    if let cached = menuCache[key] {
      return cached
    }
    guard let menuBar = copy(app, kAXMenuBarAttribute),
      let format = child(of: menuBar, titled: "Format"),
      let font = child(of: format, titled: "Font")
    else { return nil }
    for name in ["Bold", "Italic", "Strikethrough"] {
      if let item = child(of: font, titled: name) {
        menuCache[name] = item
      }
    }
    return menuCache[key]
  }

  private func copy(_ element: AXUIElement, _ name: String) -> AXUIElement? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
      let value, CFGetTypeID(value) == AXUIElementGetTypeID()
    else { return nil }
    return (value as! AXUIElement)
  }

  /// Searches a menu bar item or menu item (and the menu inside it) for a child with this title.
  private func child(of element: AXUIElement, titled title: String) -> AXUIElement? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
      let children = value as? [AXUIElement]
    else { return nil }
    for item in children {
      var itemTitle: CFTypeRef?
      AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &itemTitle)
      if (itemTitle as? String) == title {
        return item
      }
      var role: CFTypeRef?
      AXUIElementCopyAttributeValue(item, kAXRoleAttribute as CFString, &role)
      if (role as? String) == (kAXMenuRole as String), let found = child(of: item, titled: title) {
        return found
      }
    }
    return nil
  }
}
