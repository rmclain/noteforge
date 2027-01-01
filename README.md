# NoteForge

A fast, native macOS Markdown **viewer** (default) and **editor** written in Swift 6 and SwiftUI using the [BAMA](https://github.com/daveebbelaar/bama) SwiftPM template.

## Features

- **Viewer-first by default:** Renders GitHub Flavored Markdown natively through SwiftUI via [Textual](https://github.com/gonzalezreal/textual) (`StructuredText`) — syntax-highlighted code blocks, tables, inline/block LaTeX math, native text selection, and clickable relative `.md` links with zero WebKit startup overhead.
- **Instant mode switching:** Switch cleanly between **Reader** (`⌘1`), **Split** (`⌘2`), and **Edit** (`⌘3`), or quick-toggle Reader ↔ Editor with `⌘E`.
- **Native editor:** Backed by `NSTextView` with native Find & Replace (`⌘F`), undo/redo, heading jump from the outline, and a formatting bar (headings, bold, italic, inline code, links, lists, tasks, quotes, code blocks).
- **Live disk reload:** Automatically reloads the active file when edited by another app or coding agent, or prompts gently if you have unsaved edits.
- **Collapsible sidebar:** Document **Outline** (powered by Apple's `swift-markdown`), searchable **Folder** browser, and pinned/recent files (**Recents**).
- **Finder & CLI integration:** Double-click `.md` / `.markdown` files via Finder, drag files or folders onto the window, or launch directly from the terminal.

## Requirements

- macOS 26.0 or later
- Xcode 26+ (Swift 6.2+ toolchain; no Xcode GUI needed)

## Build & Run

```bash
# Clone the repository
git clone https://github.com/rmclain/noteforge.git
cd noteforge

# Release build and install to ~/Applications/NoteForge.app
./build.sh

# Build, install, and launch NoteForge
./build.sh --open

# Faster debug build
./build.sh --debug

# Open a specific Markdown file from the terminal
~/Applications/NoteForge.app/Contents/MacOS/NoteForge path/to/README.md

# Print app version
~/Applications/NoteForge.app/Contents/MacOS/NoteForge --version
```

`build.sh` automatically signs the app with an available Apple Development certificate (or set `SIGN_IDENTITY` to choose one), falling back to ad-hoc signing for local use.

## Test & Verify

```bash
# Pure-Swift unit tests (NoteForgeKit via Swift Testing)
swift test --scratch-path ~/Library/Developer/NoteForge/test-build

# In-app end-to-end self-test on an isolated /tmp store
tools/selftest.sh

# 4 pt layout grid lint
tools/grid-lint.sh

# Light and dark mode visual snapshots + layout geometry verification
tools/snap.sh
swift tools/check-layout.swift /tmp/NoteForge-shots/*-layout.json
```

## Project Layout

- `Package.swift` — SwiftPM manifest (`NoteForgeKit`, `NoteForge`, `NoteForgeKitTests`)
- `Sources/NoteForgeKit/` — Pure Swift Markdown AST analyzer, YAML frontmatter parser, workspace scanner, and formatting helpers
- `Sources/NoteForge/` — SwiftUI app, Textual reader, `NSTextView` editor, `FileWatcher`, Settings, `--selftest`, and snapshot runner
- `Tests/NoteForgeKitTests/` — Swift Testing unit tests
- `Icon/AppIcon.icon/` — Liquid Glass macOS app icon compiled via `tools/make_icon.sh`
- `build.sh` — Compiles, bundles SPM resources and icon, signs, and installs `~/Applications/NoteForge.app`
- `tools/` — Self-test (`selftest.sh`), visual snapshot (`snap.sh`), layout checks (`grid-lint.sh`, `check-layout.swift`), and icon build/review scripts (`make_icon.sh`, `icon_review.sh`)

## License

NoteForge is released under the [MIT License](LICENSE).
