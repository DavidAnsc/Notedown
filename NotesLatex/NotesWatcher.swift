import AppKit
import ApplicationServices
import Combine

private let notesBundleID: String = "com.apple.Notes"

private let axCallback: AXObserverCallback = { _, _, notification, refcon in
  guard let refcon else { return }
  let watcher: NotesWatcher = Unmanaged<NotesWatcher>.fromOpaque(refcon).takeUnretainedValue()
  let isValueChange: Bool = (notification as String) == (kAXValueChangedNotification as String)
  let isRowChange: Bool = (notification as String) == (kAXSelectedRowsChangedNotification as String)
  MainActor.assumeIsolated {
    if isValueChange {
      watcher.contentChanged()
    }
    if isRowChange {
      watcher.noteSwitched()
    }
    watcher.scheduleUpdate()
  }
}

/// Watches the Notes caret through the Accessibility API and shows the rendered
/// LaTeX expression under the caret in an overlay panel.
@MainActor
final class NotesWatcher: ObservableObject {
  private let windowRadius: Int = 1_000
  private let fontSize: CGFloat = 20
  private let renderer: LatexRenderer = LatexRenderer()
  private let panel: OverlayPanel = OverlayPanel()
  private var observer: AXObserver?
  private var appElement: AXUIElement?
  private var observedPID: pid_t = 0
  private var updatePending: Bool = false
  private var shownLatex: String?
  private var shownRect: CGRect?
  private var scrollMonitor: Any?
  private var scrollSettle: DispatchWorkItem?
  private var tokens: [NSObjectProtocol] = []
  private let markdown: MarkdownFormatter = MarkdownFormatter()
  private var lastFocused: AXUIElement?
  private var lastCharCount: Int = 0
  private let outlinePanel: OutlinePanel = OutlinePanel()
  private var outlineElement: AXUIElement?
  private var outlineItems: [OutlineItem] = []
  private var outlineNoteTitle: OutlineItem?
  private var outlineRefresh: DispatchWorkItem?

  @Published var isEnabled: Bool = UserDefaults.standard.object(forKey: "latexEnabled") as? Bool ?? true {
    didSet {
      UserDefaults.standard.set(isEnabled, forKey: "latexEnabled")
      isEnabled ? scheduleUpdate() : hidePanel()
    }
  }
  @Published var isMarkdownEnabled: Bool = UserDefaults.standard.object(forKey: "markdownEnabled") as? Bool ?? true {
    didSet { UserDefaults.standard.set(isMarkdownEnabled, forKey: "markdownEnabled") }
  }
  @Published var isOutlineEnabled: Bool = UserDefaults.standard.object(forKey: "outlineEnabled") as? Bool ?? true {
    didSet {
      UserDefaults.standard.set(isOutlineEnabled, forKey: "outlineEnabled")
      isOutlineEnabled ? scheduleUpdate() : hideOutline()
    }
  }
  @Published private(set) var isTrusted: Bool = AXIsProcessTrusted()

  init() {
    let workspace: NotificationCenter = NSWorkspace.shared.notificationCenter
    tokens.append(workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
      let app: NSRunningApplication? = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
      MainActor.assumeIsolated { self?.applicationActivated(app) }
    })
    tokens.append(workspace.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
      let app: NSRunningApplication? = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
      MainActor.assumeIsolated {
        if app?.bundleIdentifier == notesBundleID { self?.detach() }
      }
    })
    // Posted system-wide whenever any app's Accessibility permission changes.
    tokens.append(DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
        MainActor.assumeIsolated { self?.refreshTrust() }
      }
    })

    scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] _ in
      MainActor.assumeIsolated { self?.handleScroll() }
    }

    outlinePanel.model.onSelect = { [weak self] item in
      self?.jump(to: item)
    }

    attachToRunningNotes()
  }

  func requestTrust() {
    let options: CFDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    isTrusted = AXIsProcessTrustedWithOptions(options)
    attachToRunningNotes()
  }

  // MARK: - Notes process tracking

  private func refreshTrust() {
    isTrusted = AXIsProcessTrusted()
    attachToRunningNotes()
  }

  private func attachToRunningNotes() {
    guard let notes = NSRunningApplication.runningApplications(withBundleIdentifier: notesBundleID).first else { return }
    attach(pid: notes.processIdentifier)
  }

  private func applicationActivated(_ app: NSRunningApplication?) {
    guard let app, app.bundleIdentifier == notesBundleID else {
      hidePanel()
      hideOutline()
      return
    }
    attach(pid: app.processIdentifier)
    scheduleUpdate()
  }

  private func attach(pid: pid_t) {
    // Check live: the permission can be granted at any time after launch.
    let trusted: Bool = AXIsProcessTrusted()
    if isTrusted != trusted {
      isTrusted = trusted
    }
    guard trusted, observedPID != pid else { return }
    detach()

    var created: AXObserver?
    guard AXObserverCreate(pid, axCallback, &created) == .success, let created else { return }
    let app: AXUIElement = AXUIElementCreateApplication(pid)
    let refcon: UnsafeMutableRawPointer = Unmanaged.passUnretained(self).toOpaque()
    let focusResult: AXError = AXObserverAddNotification(created, app, kAXFocusedUIElementChangedNotification as CFString, refcon)
    let selectionResult: AXError = AXObserverAddNotification(created, app, kAXSelectedTextChangedNotification as CFString, refcon)
    // Only count as attached when Notes accepted the observer, so the next activation retries.
    guard focusResult == .success, selectionResult == .success else { return }
    AXObserverAddNotification(created, app, kAXValueChangedNotification as CFString, refcon)
    AXObserverAddNotification(created, app, kAXWindowMovedNotification as CFString, refcon)
    AXObserverAddNotification(created, app, kAXWindowResizedNotification as CFString, refcon)
    AXObserverAddNotification(created, app, kAXSelectedRowsChangedNotification as CFString, refcon)
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)

    observer = created
    appElement = app
    observedPID = pid
  }

  private func detach() {
    if let observer {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }
    observer = nil
    appElement = nil
    observedPID = 0
    hidePanel()
    hideOutline()
  }

  // MARK: - Updates

  /// Merges bursts of AX notifications into at most one lookup per frame.
  func scheduleUpdate() {
    guard !updatePending else { return }
    updatePending = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { [weak self] in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.updatePending = false
        self.update()
      }
    }
  }

  private func handleScroll() {
    guard panel.isVisible || scrollSettle != nil else { return }
    hidePanel()
    scrollSettle?.cancel()
    let work: DispatchWorkItem = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        self?.scrollSettle = nil
        self?.scheduleUpdate()
      }
    }
    scrollSettle = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
  }

  private func update() {
    guard isEnabled || isMarkdownEnabled || isOutlineEnabled,
      scrollSettle == nil,
      let appElement,
      NSWorkspace.shared.frontmostApplication?.processIdentifier == observedPID,
      let focused = element(appElement, kAXFocusedUIElementAttribute),
      let selection = rangeValue(focused, kAXSelectedTextRangeAttribute),
      let total = attribute(focused, kAXNumberOfCharactersAttribute) as? Int
    else {
      lastFocused = nil
      hidePanel()
      // Scrolling only pauses updates; the outline stays put beside the window.
      if scrollSettle == nil {
        updateOutline(focused: nil, caret: nil)
      }
      return
    }

    // Exactly one more character in the same text area means the user just typed it.
    let justTyped: Bool = lastFocused.map { CFEqual($0, focused) } == true && total == lastCharCount + 1 && selection.length == 0
    lastFocused = focused
    lastCharCount = total

    updateOutline(focused: focused, caret: selection.location)

    let caret: Int = selection.location
    let start: Int = max(0, caret - windowRadius)
    let end: Int = min(total, caret + windowRadius)
    guard end > start,
      let window = parameterized(focused, kAXStringForRangeParameterizedAttribute, range: CFRange(location: start, length: end - start)) as? String
    else {
      hidePanel()
      return
    }

    if isMarkdownEnabled && justTyped && applyMarkdown(window: window as NSString, windowStart: start, caret: caret, focused: focused, app: appElement) {
      hidePanel()
      return
    }

    guard isEnabled,
      let match = LatexLocator.enclosingExpression(in: window as NSString, caret: caret - start, startsAtTextBeginning: start == 0)
    else {
      hidePanel()
      return
    }

    let absolute: CFRange = CFRange(location: match.range.location + start, length: match.range.length)
    guard let boundsValue = parameterized(focused, kAXBoundsForRangeParameterizedAttribute, range: absolute),
      CFGetTypeID(boundsValue) == AXValueGetTypeID()
    else {
      hidePanel()
      return
    }
    var rect: CGRect = .zero
    guard AXValueGetValue(boundsValue as! AXValue, .cgRect, &rect), !rect.isEmpty else {
      hidePanel()
      return
    }

    // Same expression in the same place: nothing to redo.
    if panel.isVisible && shownLatex == match.latex && shownRect == rect { return }

    guard let image = renderer.image(for: match.latex, isDisplay: match.isDisplay, fontSize: fontSize, appearance: panel.effectiveAppearance) else {
      hidePanel()
      return
    }
    shownLatex = match.latex
    shownRect = rect
    panel.show(image: image, nextTo: rect)
  }

  /// Converts the markdown just completed before the caret into Notes formatting. Returns true if it did.
  private func applyMarkdown(window: NSString, windowStart: Int, caret: Int, focused: AXUIElement, app: AXUIElement) -> Bool {
    let caretInWindow: Int = caret - windowStart
    guard caretInWindow > 0, caretInWindow <= window.length else { return false }
    let before: NSRange = NSRange(location: 0, length: caretInWindow)
    let newline: NSRange = window.rangeOfCharacter(from: .newlines, options: .backwards, range: before)
    // Without a line break in the window, only trust a line that starts at the top of the note.
    guard newline.location != NSNotFound || windowStart == 0 else { return false }
    let lineStartInWindow: Int = newline.location == NSNotFound ? 0 : NSMaxRange(newline)
    let linePrefix: String = window.substring(with: NSRange(location: lineStartInWindow, length: caretInWindow - lineStartInWindow))
    guard let action = MarkdownRules.action(forLinePrefix: linePrefix) else { return false }

    markdown.apply(action, in: focused, app: app, pid: observedPID, caret: caret, lineStart: windowStart + lineStartInWindow)
    // Our own edit changes the character count; don't treat it as typing.
    lastCharCount = (attribute(focused, kAXNumberOfCharactersAttribute) as? Int) ?? lastCharCount
    return true
  }

  private func hidePanel() {
    shownLatex = nil
    shownRect = nil
    panel.hide()
  }

  // MARK: - Outline

  /// Called on every text change; re-reads the titles once typing pauses.
  func contentChanged() {
    guard isOutlineEnabled, outlineElement != nil else { return }
    outlineRefresh?.cancel()
    let work: DispatchWorkItem = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard let self, let element = self.outlineElement else { return }
        self.outlineRefresh = nil
        (self.outlineNoteTitle, self.outlineItems) = OutlineReader.splitNoteTitle(self.readOutline(element))
        self.scheduleUpdate()
      }
    }
    outlineRefresh = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
  }

  /// Called when a different note is selected in the note list; re-reads the titles once it has loaded.
  func noteSwitched() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
      MainActor.assumeIsolated {
        self?.outlineElement = nil
        self?.scheduleUpdate()
      }
    }
  }

  private func updateOutline(focused: AXUIElement?, caret: Int?) {
    guard isOutlineEnabled,
      let appElement,
      NSWorkspace.shared.frontmostApplication?.processIdentifier == observedPID
    else {
      hideOutline()
      return
    }
    var textArea: AXUIElement? = focused
    var caretLocation: Int? = caret
    if textArea.map({ isTextArea($0) }) != true {
      // Focus is elsewhere in Notes (note list, sidebar, search): use the note text area of the front window.
      textArea = element(appElement, kAXFocusedWindowAttribute).flatMap { noteTextArea(in: $0, depth: 0) }
      caretLocation = textArea.flatMap { rangeValue($0, kAXSelectedTextRangeAttribute)?.location }
    }
    guard let textArea,
      let window = element(textArea, kAXWindowAttribute),
      let windowFrame = frame(of: window)
    else {
      hideOutline()
      return
    }
    // A different note (or text area): read its titles right away.
    if outlineElement.map({ CFEqual($0, textArea) }) != true {
      outlineRefresh?.cancel()
      outlineRefresh = nil
      outlineElement = textArea
      (outlineNoteTitle, outlineItems) = OutlineReader.splitNoteTitle(readOutline(textArea))
    }
    guard !outlineItems.isEmpty else {
      outlinePanel.hide()
      return
    }
    let currentID: Int? = outlineItems.last { $0.location <= (caretLocation ?? 0) }?.id
    outlinePanel.show(noteTitle: outlineNoteTitle, items: outlineItems, currentID: currentID, beside: windowFrame)
  }

  private func isTextArea(_ element: AXUIElement) -> Bool {
    (attribute(element, kAXRoleAttribute) as? String) == (kAXTextAreaRole as String)
  }

  /// Finds the note body in a Notes window, skipping the note and folder lists.
  private func noteTextArea(in element: AXUIElement, depth: Int) -> AXUIElement? {
    if isTextArea(element) {
      return element
    }
    guard depth < 6, let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
    let skippedRoles: Set<String> = [kAXTableRole as String, kAXOutlineRole as String, kAXListRole as String]
    for child in children {
      if let role = attribute(child, kAXRoleAttribute) as? String, skippedRoles.contains(role) {
        continue
      }
      if let found = noteTextArea(in: child, depth: depth + 1) {
        return found
      }
    }
    return nil
  }

  private func readOutline(_ textArea: AXUIElement) -> [OutlineItem] {
    guard let total = attribute(textArea, kAXNumberOfCharactersAttribute) as? Int, total > 0,
      let note = parameterized(textArea, kAXAttributedStringForRangeParameterizedAttribute, range: CFRange(location: 0, length: total)) as? NSAttributedString
    else { return [] }
    return OutlineReader.titles(in: note)
  }

  private func jump(to item: OutlineItem) {
    guard let outlineElement else { return }
    var range: CFRange = CFRange(location: item.location, length: 0)
    guard let value = AXValueCreate(.cfRange, &range) else { return }
    AXUIElementSetAttributeValue(outlineElement, kAXSelectedTextRangeAttribute as CFString, value)
  }

  private func hideOutline() {
    outlineRefresh?.cancel()
    outlineRefresh = nil
    outlineElement = nil
    outlineItems = []
    outlineNoteTitle = nil
    outlinePanel.hide()
  }

  // MARK: - AX helpers

  private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
  }

  private func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
    guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
  }

  private func frame(of element: AXUIElement) -> CGRect? {
    guard let position = attribute(element, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
      let size = attribute(element, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID()
    else { return nil }
    var origin: CGPoint = .zero
    var extent: CGSize = .zero
    guard AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
    return CGRect(origin: origin, size: extent)
  }

  private func rangeValue(_ element: AXUIElement, _ name: String) -> CFRange? {
    guard let value = attribute(element, name), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
    var range: CFRange = CFRange()
    return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range : nil
  }

  private func parameterized(_ element: AXUIElement, _ name: String, range: CFRange) -> CFTypeRef? {
    var mutableRange: CFRange = range
    guard let parameter = AXValueCreate(.cfRange, &mutableRange) else { return nil }
    var value: CFTypeRef?
    return AXUIElementCopyParameterizedAttributeValue(element, name as CFString, parameter, &value) == .success ? value : nil
  }
}
