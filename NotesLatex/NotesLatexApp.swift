import ServiceManagement
import SwiftUI

@main
struct NotesLatexApp: App {
  @StateObject private var watcher: NotesWatcher = NotesWatcher()
  @State private var opensAtLogin: Bool = SMAppService.mainApp.status == .enabled

  init() {
    // Register as a login item once, on first launch; the menu toggle can turn it off.
    if !UserDefaults.standard.bool(forKey: "didSetUpLoginItem") {
      UserDefaults.standard.set(true, forKey: "didSetUpLoginItem")
      try? SMAppService.mainApp.register()
    }
  }

  var body: some Scene {
    MenuBarExtra("Notedown", systemImage: "number") {
      Toggle("Show LaTeX previews", isOn: $watcher.isEnabled)
      Toggle("Convert markdown to formatting", isOn: $watcher.isMarkdownEnabled)
      Toggle("Show outline of titles", isOn: $watcher.isOutlineEnabled)
      Toggle("Open at login", isOn: Binding(
        get: { opensAtLogin },
        set: { setOpensAtLogin($0) }
      ))
      Divider()
      if watcher.isTrusted {
        Text("Accessibility access granted")
      } else {
        Button("Grant Accessibility Access…") {
          watcher.requestTrust()
        }
      }
      Divider()
      Button("Quit Notedown") {
        NSApplication.shared.terminate(nil)
      }
      .keyboardShortcut("q")
    }
  }

  private func setOpensAtLogin(_ enabled: Bool) {
    if enabled {
      try? SMAppService.mainApp.register()
    } else {
      try? SMAppService.mainApp.unregister()
    }
    opensAtLogin = SMAppService.mainApp.status == .enabled
  }
}
