import Foundation
import Markdown

/// A single heading extracted from a Markdown document for the outline / TOC.
public struct HeadingItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let level: Int
    public let title: String
    /// 1-based line number in the full source document (including frontmatter if present).
    public let line: Int

    public init(id: String, level: Int, title: String, line: Int) {
        self.id = id
        self.level = level
        self.title = title
        self.line = line
    }
}

/// A parsed key-value entry from YAML frontmatter.
public struct FrontmatterEntry: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { key }
    public let key: String
    public let value: String

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}

/// Extracted YAML frontmatter block (`--- ... ---`) at the start of a Markdown file.
public struct Frontmatter: Equatable, Sendable {
    public let raw: String
    public let entries: [FrontmatterEntry]
    public let lineCount: Int

    public init(raw: String, entries: [FrontmatterEntry], lineCount: Int) {
        self.raw = raw
        self.entries = entries
        self.lineCount = lineCount
    }

    public func value(forKey key: String) -> String? {
        let lowered = key.lowercased()
        return entries.first { $0.key.lowercased() == lowered }?.value
    }

    public var title: String? {
        let candidate = value(forKey: "title")?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (candidate?.isEmpty == false) ? candidate : nil
    }

    public var tags: [String] {
        guard let rawTags = value(forKey: "tags") else { return [] }
        let trimmed = rawTags.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
        guard !trimmed.isEmpty else { return [] }
        return trimmed
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"'")) }
            .filter { !$0.isEmpty }
    }
}

/// Quantitative metrics about a Markdown document.
public struct DocumentStats: Equatable, Sendable {
    public let wordCount: Int
    public let characterCount: Int
    public let lineCount: Int
    public let headingCount: Int
    public let codeBlockCount: Int
    public let taskCount: Int
    public let completedTaskCount: Int
    public let readingTimeMinutes: Int

    public init(
        wordCount: Int,
        characterCount: Int,
        lineCount: Int,
        headingCount: Int,
        codeBlockCount: Int,
        taskCount: Int,
        completedTaskCount: Int,
        readingTimeMinutes: Int
    ) {
        self.wordCount = wordCount
        self.characterCount = characterCount
        self.lineCount = lineCount
        self.headingCount = headingCount
        self.codeBlockCount = codeBlockCount
        self.taskCount = taskCount
        self.completedTaskCount = completedTaskCount
        self.readingTimeMinutes = readingTimeMinutes
    }
}

/// Complete pure-Swift analysis of a Markdown source string.
public struct MarkdownAnalysis: Equatable, Sendable {
    public let frontmatter: Frontmatter?
    /// The Markdown content with leading YAML frontmatter removed (ready for rendering).
    public let bodyMarkdown: String
    public let headings: [HeadingItem]
    public let stats: DocumentStats
    public let inferredTitle: String?

    public init(
        frontmatter: Frontmatter?,
        bodyMarkdown: String,
        headings: [HeadingItem],
        stats: DocumentStats,
        inferredTitle: String?
    ) {
        self.frontmatter = frontmatter
        self.bodyMarkdown = bodyMarkdown
        self.headings = headings
        self.stats = stats
        self.inferredTitle = inferredTitle
    }
}

/// Pure-Swift Markdown AST analyzer backed by Apple's `swift-markdown`.
public enum MarkdownAnalyzer {
    /// Analyzes raw Markdown into frontmatter, clean renderable body, heading outline, and stats.
    public static func analyze(_ source: String) -> MarkdownAnalysis {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let (frontmatter, bodyMarkdown, lineOffset) = extractFrontmatter(from: normalized)
        let document = Document(parsing: bodyMarkdown)

        var walker = AnalysisWalker(lineOffset: lineOffset)
        walker.visit(document)

        let words = countWords(in: bodyMarkdown)
        let lines = normalized.isEmpty ? 0 : normalized.split(separator: "\n", omittingEmptySubsequences: false).count
        let readingMinutes = words == 0 ? 0 : max(1, Int(ceil(Double(words) / 220.0)))

        let stats = DocumentStats(
            wordCount: words,
            characterCount: normalized.count,
            lineCount: lines,
            headingCount: walker.headings.count,
            codeBlockCount: walker.codeBlockCount,
            taskCount: walker.taskCount,
            completedTaskCount: walker.completedTaskCount,
            readingTimeMinutes: readingMinutes
        )

        let inferredTitle = frontmatter?.title
            ?? walker.headings.first(where: { $0.level == 1 })?.title
            ?? walker.headings.first?.title

        return MarkdownAnalysis(
            frontmatter: frontmatter,
            bodyMarkdown: bodyMarkdown,
            headings: walker.headings,
            stats: stats,
            inferredTitle: inferredTitle
        )
    }

    /// Resolves a display title from Markdown content and an optional file URL.
    public static func displayTitle(for source: String, fileURL: URL? = nil) -> String {
        let analysis = analyze(source)
        if let title = analysis.inferredTitle, !title.isEmpty {
            return title
        }
        if let fileURL {
            let base = fileURL.deletingPathExtension().lastPathComponent
            if !base.isEmpty { return base }
        }
        return "Untitled"
    }

    /// Produces a GitHub-style URL slug for a heading title.
    public static func slugify(_ text: String) -> String {
        var result = ""
        var previousWasDash = false
        for scalar in text.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
                previousWasDash = false
            } else if scalar == " " || scalar == "-" || scalar == "_" {
                if !result.isEmpty && !previousWasDash {
                    result.append("-")
                    previousWasDash = true
                }
            }
        }
        while result.hasSuffix("-") { result.removeLast() }
        return result.isEmpty ? "section" : result
    }

    /// Extracts optional YAML frontmatter (`---` on line 1, closed by `---` or `...`).
    public static func extractFrontmatter(from source: String) -> (Frontmatter?, String, Int) {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        guard let first = lines.first,
              first.trimmingCharacters(in: .whitespaces) == "---" else {
            return (nil, source, 0)
        }

        var closingIndex: Int?
        for idx in 1..<lines.count {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." {
                closingIndex = idx
                break
            }
        }

        guard let end = closingIndex, end > 1 else {
            return (nil, source, 0)
        }

        let yamlLines = lines[1..<end]
        var entries: [FrontmatterEntry] = []
        var currentKey: String?
        var listValues: [String] = []

        func flushList() {
            if let key = currentKey, !listValues.isEmpty {
                entries.append(FrontmatterEntry(key: key, value: listValues.joined(separator: ", ")))
            }
            currentKey = nil
            listValues = []
        }

        for rawLine in yamlLines {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }

            if currentKey != nil, trimmed.hasPrefix("- ") {
                let item = String(trimmed.dropFirst(2))
                    .trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                if !item.isEmpty { listValues.append(item) }
                continue
            }

            if let colonIndex = line.firstIndex(of: ":") {
                flushList()
                let key = line[..<colonIndex].trimmingCharacters(in: .whitespaces)
                let rawValue = line[line.index(after: colonIndex)...]
                    .trimmingCharacters(in: .whitespaces)
                guard !key.isEmpty else { continue }
                if rawValue.isEmpty {
                    currentKey = key
                } else {
                    let unquoted = stripQuotes(rawValue)
                    entries.append(FrontmatterEntry(key: key, value: unquoted))
                }
            }
        }
        flushList()

        let rawYAML = yamlLines.joined(separator: "\n")
        let consumedLines = end + 1
        let bodyLines = lines.dropFirst(consumedLines)
        var body = bodyLines.joined(separator: "\n")
        var extraOffset = 0
        while body.hasPrefix("\n") {
            body.removeFirst()
            extraOffset += 1
        }

        let frontmatter = Frontmatter(raw: rawYAML, entries: entries, lineCount: consumedLines)
        return (frontmatter, body, consumedLines + extraOffset)
    }

    private static func stripQuotes(_ value: String) -> String {
        if (value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2)
            || (value.hasPrefix("'") && value.hasSuffix("'") && value.count >= 2)
        {
            return String(value.dropFirst().dropLast())
        }
        return value
    }

    private static func countWords(in text: String) -> Int {
        var count = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                if !inWord {
                    count += 1
                    inWord = true
                }
            } else if scalar != "'" && scalar != "-" {
                inWord = false
            }
        }
        return count
    }
}

private struct AnalysisWalker: MarkupWalker {
    let lineOffset: Int
    var headings: [HeadingItem] = []
    var codeBlockCount = 0
    var taskCount = 0
    var completedTaskCount = 0
    private var slugCounts: [String: Int] = [:]

    mutating func visitHeading(_ heading: Heading) {
        let title = heading.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty {
            let baseSlug = MarkdownAnalyzer.slugify(title)
            let seen = slugCounts[baseSlug, default: 0]
            slugCounts[baseSlug] = seen + 1
            let uniqueID = seen == 0 ? baseSlug : "\(baseSlug)-\(seen)"
            let line = (heading.range?.lowerBound.line ?? 1) + lineOffset
            headings.append(HeadingItem(id: uniqueID, level: heading.level, title: title, line: line))
        }
        descendInto(heading)
    }

    mutating func visitCodeBlock(_ codeBlock: CodeBlock) {
        codeBlockCount += 1
        descendInto(codeBlock)
    }

    mutating func visitListItem(_ listItem: ListItem) {
        if let checkbox = listItem.checkbox {
            taskCount += 1
            if checkbox == .checked {
                completedTaskCount += 1
            }
        }
        descendInto(listItem)
    }
}
