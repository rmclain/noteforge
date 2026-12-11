import Foundation
import Testing
@testable import NoteForgeKit

@Suite("MarkdownAnalyzer")
struct MarkdownAnalyzerTests {
    @Test("Extracts YAML frontmatter, tags, and strips it from body")
    func extractsFrontmatter() throws {
        let source = """
        ---
        title: "Architecture Notes"
        author: Richard
        tags: [swift, macos, markdown]
        ---

        # Heading One

        Hello **world**.
        """

        let analysis = MarkdownAnalyzer.analyze(source)
        let fm = try #require(analysis.frontmatter)
        #expect(fm.title == "Architecture Notes")
        #expect(fm.value(forKey: "author") == "Richard")
        #expect(fm.tags == ["swift", "macos", "markdown"])
        #expect(analysis.inferredTitle == "Architecture Notes")
        #expect(analysis.bodyMarkdown.hasPrefix("# Heading One"))
        #expect(analysis.headings.count == 1)
        // Line 1..5 frontmatter, line 6 blank, line 7 is `# Heading One`.
        #expect(analysis.headings[0].line == 7)
    }

    @Test("Parses YAML list-style tags in frontmatter")
    func extractsYAMLListFrontmatter() throws {
        let source = """
        ---
        title: Release Plan
        tags:
          - swiftui
          - release
        ---
        Body text.
        """
        let analysis = MarkdownAnalyzer.analyze(source)
        let fm = try #require(analysis.frontmatter)
        #expect(fm.tags == ["swiftui", "release"])
        #expect(analysis.inferredTitle == "Release Plan")
    }

    @Test("Extracts headings with levels, deduplicated slugs, and line numbers")
    func extractsHeadingsAndDeduplicatesSlugs() {
        let source = """
        # Overview
        Intro text.

        ## Setup
        ### Overview
        ## Setup
        """
        let analysis = MarkdownAnalyzer.analyze(source)
        #expect(analysis.headings.map(\.title) == ["Overview", "Setup", "Overview", "Setup"])
        #expect(analysis.headings.map(\.level) == [1, 2, 3, 2])
        #expect(analysis.headings.map(\.id) == ["overview", "setup", "overview-1", "setup-1"])
        #expect(analysis.headings.map(\.line) == [1, 4, 5, 6])
    }

    @Test("Counts words, code blocks, tasks, and reading time")
    func computesDocumentStats() {
        let source = """
        # Checklist

        - [x] Ship reader
        - [ ] Ship split view
        - [x] Add tests

        ```swift
        let x = 1
        ```
        """
        let analysis = MarkdownAnalyzer.analyze(source)
        #expect(analysis.stats.headingCount == 1)
        #expect(analysis.stats.codeBlockCount == 1)
        #expect(analysis.stats.taskCount == 3)
        #expect(analysis.stats.completedTaskCount == 2)
        #expect(analysis.stats.wordCount > 5)
        #expect(analysis.stats.readingTimeMinutes == 1)
    }

    @Test("Empty document yields zero stats and fallback title")
    func handlesEmptyDocument() {
        let analysis = MarkdownAnalyzer.analyze("")
        #expect(analysis.frontmatter == nil)
        #expect(analysis.headings.isEmpty)
        #expect(analysis.stats.wordCount == 0)
        #expect(analysis.stats.readingTimeMinutes == 0)
        #expect(MarkdownAnalyzer.displayTitle(for: "", fileURL: URL(fileURLWithPath: "/tmp/notes.md")) == "notes")
        #expect(MarkdownAnalyzer.displayTitle(for: "") == "Untitled")
    }

    @Test("Slugifies headings like GitHub", arguments: [
        ("Hello World!", "hello-world"),
        ("Swift 6 & SwiftUI", "swift-6-swiftui"),
        ("  Multiple   Spaces  ", "multiple-spaces"),
        ("???", "section"),
    ])
    func slugifies(_ input: String, expected: String) {
        #expect(MarkdownAnalyzer.slugify(input) == expected)
    }
}

@Suite("WorkspaceScanner")
struct WorkspaceScannerTests {
    @Test("Scans Markdown files recursively and ignores hidden/build folders")
    func scansFolderAndSkipsIgnoredDirs() throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "NoteForgeScannerTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }

        try FileManager.default.createDirectory(at: root.appending(path: "docs"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appending(path: ".git"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appending(path: "node_modules"), withIntermediateDirectories: true)

        try "# Root".write(to: root.appending(path: "README.md"), atomically: true, encoding: .utf8)
        try "# Guide".write(to: root.appending(path: "docs/guide.markdown"), atomically: true, encoding: .utf8)
        try "ignored".write(to: root.appending(path: ".git/info.md"), atomically: true, encoding: .utf8)
        try "ignored".write(to: root.appending(path: "node_modules/pkg.md"), atomically: true, encoding: .utf8)
        try "binary".write(to: root.appending(path: "image.png"), atomically: true, encoding: .utf8)

        let entries = WorkspaceScanner.scanFolder(root)
        #expect(entries.map(\.relativePath) == ["README.md", "docs/guide.markdown"])

        let filtered = WorkspaceScanner.filter(entries, query: "guide")
        #expect(filtered.map(\.name) == ["guide"])
    }
}

@Suite("MarkdownFormatting")
struct MarkdownFormattingTests {
    @Test("Toggles inline bold and italic wrapping")
    func togglesInlineMarkers() {
        #expect(MarkdownFormatting.apply(.bold, to: "hello") == "**hello**")
        #expect(MarkdownFormatting.apply(.bold, to: "**hello**") == "hello")
        #expect(MarkdownFormatting.apply(.italic, to: "hello") == "*hello*")
        #expect(MarkdownFormatting.apply(.inlineCode, to: "") == "`code`")
    }

    @Test("Replaces existing heading level cleanly")
    func formatsHeadings() {
        #expect(MarkdownFormatting.apply(.heading(2), to: "Intro") == "## Intro")
        #expect(MarkdownFormatting.apply(.heading(3), to: "# Intro") == "### Intro")
    }

    @Test("Prefixes multi-line task lists without duplicating")
    func formatsTaskLists() {
        let result = MarkdownFormatting.apply(.taskList, to: "One\n- [ ] Two")
        #expect(result == "- [ ] One\n- [ ] Two")
    }
}
