import Foundation
import SwiftData

/// Sample data for snapshot mode (`APP_SEED=1`) and first-launch welcome guide.
enum SeedData {
    static let welcomeMarkdown = """
    ---
    title: Welcome to NoteForge
    tags: [markdown, macos, swift]
    ---

    # Welcome to NoteForge

    NoteForge is a fast, native macOS Markdown **viewer** and **editor** built in Swift and SwiftUI.
    Open any `.md` file from Finder, drag a file onto this window, or press **Command-O**.

    ## Quick Shortcuts

    | Shortcut | Action |
    | --- | --- |
    | `⌘1` / `⌘2` / `⌘3` | Switch between **Reader**, **Split**, and **Edit** |
    | `⌘E` | Quick toggle between Reader and Edit |
    | `⌘O` / `⇧⌘O` | Open a Markdown file or folder |
    | `⌘S` | Save changes to disk |
    | `⌘F` | Find and replace inside the editor |

    ## Native Rendering

    Code blocks render with syntax highlighting, and math expressions render inline like $E = mc^2$.

    ```swift
    import NoteForgeKit

    let analysis = MarkdownAnalyzer.analyze("# Fast Markdown")
    print(analysis.stats.wordCount)
    ```

    > Tip: When another tool or agent edits the open file on disk, NoteForge reloads it automatically so your Reader view stays up to date.

    ## Checklist

    - [x] Instant native SwiftUI Reader mode by default
    - [x] Live side-by-side Split editor and formatting bar
    - [x] Automatic reload when files change on disk
    - [ ] Open your own Markdown notes with `⌘O`
    """

    static func insertIfRequested(into model: AppModel) {
        guard ProcessInfo.processInfo.environment["APP_SEED"] == "1" else { return }
        guard Store.isOverridden else { return }

        let context = model.container.mainContext
        let existing = (try? context.fetchCount(FetchDescriptor<RecentDocument>())) ?? 0
        guard existing == 0 else { return }

        let samples: [(String, String, Bool)] = [
            ("/tmp/NoteForge-Samples/README.md", "Project README", true),
            ("/tmp/NoteForge-Samples/Architecture.md", "Architecture Notes", true),
            ("/tmp/NoteForge-Samples/Release-Checklist.md", "Release Checklist", false),
            ("/tmp/NoteForge-Samples/Meeting-Notes.md", "Weekly Sync Notes", false),
        ]
        for (index, sample) in samples.enumerated() {
            let doc = RecentDocument(
                path: sample.0,
                title: sample.1,
                lastOpenedAt: Date.now.addingTimeInterval(Double(-index * 3600)),
                isPinned: sample.2
            )
            context.insert(doc)
        }
        try? context.save()
    }
}
