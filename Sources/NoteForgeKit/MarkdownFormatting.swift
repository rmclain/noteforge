import Foundation

/// Pure-Swift helpers for applying Markdown formatting actions in the raw editor.
public enum MarkdownFormatting {
    public enum Action: Sendable {
        case bold
        case italic
        case inlineCode
        case strikethrough
        case link
        case heading(Int)
        case bulletList
        case taskList
        case codeBlock
        case blockquote
    }

    /// Applies a formatting action to `selectedText` and returns the replacement text.
    public static func apply(_ action: Action, to selectedText: String) -> String {
        switch action {
        case .bold:
            return toggleWrap(selectedText, marker: "**", placeholder: "bold text")
        case .italic:
            return toggleWrap(selectedText, marker: "*", placeholder: "italic text")
        case .inlineCode:
            return toggleWrap(selectedText, marker: "`", placeholder: "code")
        case .strikethrough:
            return toggleWrap(selectedText, marker: "~~", placeholder: "strikethrough")
        case .link:
            let label = selectedText.isEmpty ? "link text" : selectedText
            return "[\(label)](https://)"
        case .heading(let level):
            let clamped = min(max(level, 1), 6)
            let prefix = String(repeating: "#", count: clamped) + " "
            let cleaned = stripHeadingPrefix(selectedText)
            return cleaned.isEmpty ? "\(prefix)Heading" : "\(prefix)\(cleaned)"
        case .bulletList:
            return prefixLines(selectedText.isEmpty ? "List item" : selectedText, prefix: "- ")
        case .taskList:
            return prefixLines(selectedText.isEmpty ? "Task item" : selectedText, prefix: "- [ ] ")
        case .blockquote:
            return prefixLines(selectedText.isEmpty ? "Quote" : selectedText, prefix: "> ")
        case .codeBlock:
            let body = selectedText.isEmpty ? "// code" : selectedText
            return "```\n\(body)\n```"
        }
    }

    private static func toggleWrap(_ text: String, marker: String, placeholder: String) -> String {
        if text.isEmpty {
            return "\(marker)\(placeholder)\(marker)"
        }
        if text.hasPrefix(marker), text.hasSuffix(marker), text.count >= marker.count * 2 {
            return String(text.dropFirst(marker.count).dropLast(marker.count))
        }
        return "\(marker)\(text)\(marker)"
    }

    private static func stripHeadingPrefix(_ text: String) -> String {
        var idx = text.startIndex
        while idx < text.endIndex, text[idx] == "#" {
            idx = text.index(after: idx)
        }
        if idx > text.startIndex, idx < text.endIndex, text[idx] == " " {
            return String(text[text.index(after: idx)...])
        }
        return text
    }

    private static func prefixLines(_ text: String, prefix: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                if line.hasPrefix(prefix) { return String(line) }
                return "\(prefix)\(line)"
            }
            .joined(separator: "\n")
    }
}
