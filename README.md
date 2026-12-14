# Notedown

Markdown, outlines and LaTeX, inside Apple Notes.

Notedown is a small menu bar app for macOS. It works alongside Apple Notes and adds three things:

- **Markdown to formatting.** Type markdown and get real Notes styles as you write.
- **Outline.** A foldable list of the note's titles and headings, docked beside the Notes window. Click an item to jump to it.
- **LaTeX previews.** Put the caret inside an equation and see it rendered in a small floating panel.

Each feature can be switched on or off from the menu bar. Notedown has no Dock icon, no account and makes no network requests.

Website: https://davidansc.github.io/Notedown/

## Install

1. Download `Notedown.zip` from the [latest release](https://github.com/DavidAnsc/Notedown/releases/latest).
2. Unzip it and move `Notedown.app` to your Applications folder.
3. Open it. A `#` icon appears in the menu bar.
4. Choose **Grant Accessibility Access…** from the menu and turn on Notedown in System Settings → Privacy & Security → Accessibility.

Notedown needs macOS 26 or later. The app is signed with a Developer ID and notarized by Apple. It opens at login by default; turn this off with **Open at login** in the menu.

## Markdown

Type these at the start of a line:

| Type | Get |
| --- | --- |
| `# ` | Title |
| `## ` | Heading |
| `### ` | Subheading |
| `> ` | Block quote |
| ` ``` ` | Toggle a monostyled code block |

And these anywhere in a line:

| Type | Get |
| --- | --- |
| `**text**` or `__text__` | **Bold** |
| `*text*` or `_text_` | *Italic* |
| `~~text~~` | ~~Strikethrough~~ |

Inline styles are not applied inside code blocks.

## LaTeX

Write equations between `$…$`, `$$…$$`, `\(…\)` or `\[…\]`. When the caret is inside one, Notedown shows a rendered preview next to it. The note's text is never changed.

`$` follows Pandoc's rules: the opening `$` must be followed by a non-space, and the closing `$` must be preceded by a non-space and not followed by a digit, so prices like `$5 and $10` are left alone.

## How it works

Apple Notes has no plugin system, so Notedown works from the outside through the macOS Accessibility API. It reads the text around the caret, finds equations and markdown markers, and applies formatting the same way you would, through Notes' own menu items and keyboard shortcuts. Because of this it depends on the English Notes interface.

## Build from source

The Xcode project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project NotesLatex.xcodeproj -scheme NotesLatex -destination "platform=macOS" -derivedDataPath build build
```

Signing settings in `project.yml` are set to the author's team; change `CODE_SIGN_IDENTITY` and `DEVELOPMENT_TEAM` to your own before building.

Run the tests:

```bash
xcodebuild -project NotesLatex.xcodeproj -scheme NotesLatex -destination "platform=macOS" -derivedDataPath build test
```

LaTeX is rendered with [SwiftMath](https://github.com/mgriebling/SwiftMath).
