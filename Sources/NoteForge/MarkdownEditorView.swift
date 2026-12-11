import AppKit
import NoteForgeKit
import SwiftUI

/// High-performance native macOS Markdown editor wrapping `NSTextView`
/// with native find bar (Cmd-F), undo/redo, heading line jumping, and
/// formatting commands.
struct MarkdownEditorView: View {
    @Binding var text: String
    let scrollTargetLine: Int?
    let scrollToken: UUID
    let pendingFormatAction: MarkdownFormatting.Action?
    let pendingFormatToken: UUID
    let onFormat: (MarkdownFormatting.Action) -> Void

    @AppStorage("noteforge.editorFontSize") private var editorFontSize: Double = 14

    var body: some View {
        VStack(spacing: 0) {
            EditorFormattingBar(onFormat: onFormat)
            Divider()
            NativeMarkdownTextView(
                text: $text,
                fontSize: editorFontSize,
                scrollTargetLine: scrollTargetLine,
                scrollToken: scrollToken,
                pendingFormatAction: pendingFormatAction,
                pendingFormatToken: pendingFormatToken
            )
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}

private struct EditorFormattingBar: View {
    let onFormat: (MarkdownFormatting.Action) -> Void

    var body: some View {
        HStack(spacing: Space.xs) {
            FormatButton(label: "Heading", symbol: "number") { onFormat(.heading(2)) }
            FormatButton(label: "Bold", symbol: "bold") { onFormat(.bold) }
            FormatButton(label: "Italic", symbol: "italic") { onFormat(.italic) }
            FormatButton(label: "Inline Code", symbol: "chevron.left.forwardslash.chevron.right") { onFormat(.inlineCode) }
            FormatButton(label: "Link", symbol: "link") { onFormat(.link) }
            Divider()
                .frame(height: 16)
                .padding(.horizontal, Space.xs)
            FormatButton(label: "Bullet List", symbol: "list.bullet") { onFormat(.bulletList) }
            FormatButton(label: "Task List", symbol: "checklist") { onFormat(.taskList) }
            FormatButton(label: "Quote", symbol: "text.quote") { onFormat(.blockquote) }
            FormatButton(label: "Code Block", symbol: "curlybraces") { onFormat(.codeBlock) }
            Spacer()
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.xs)
        .background(.bar)
    }
}

private struct FormatButton: View {
    let label: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct NativeMarkdownTextView: NSViewRepresentable {
    @Binding var text: String
    let fontSize: Double
    let scrollTargetLine: Int?
    let scrollToken: UUID
    let pendingFormatAction: MarkdownFormatting.Action?
    let pendingFormatToken: UUID

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let textView = NSTextView()
        textView.delegate = context.coordinator
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textColor = .labelColor
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = NSSize(width: 20, height: 20)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.defaultParagraphStyle = Self.paragraphStyle()
        textView.string = text

        scrollView.documentView = textView
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        if textView.string != text {
            let selected = textView.selectedRanges
            context.coordinator.isUpdatingFromSwiftUI = true
            textView.string = text
            textView.selectedRanges = selected
            context.coordinator.isUpdatingFromSwiftUI = false
        }

        let targetFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        if textView.font != targetFont {
            textView.font = targetFont
        }

        if let line = scrollTargetLine, context.coordinator.lastScrollToken != scrollToken {
            context.coordinator.lastScrollToken = scrollToken
            scroll(textView: textView, toLine: line)
        }

        if let action = pendingFormatAction, context.coordinator.lastFormatToken != pendingFormatToken {
            context.coordinator.lastFormatToken = pendingFormatToken
            applyFormatting(action, in: textView)
        }
    }

    private func scroll(textView: NSTextView, toLine targetLine: Int) {
        let string = textView.string as NSString
        var line = 1
        var index = 0
        while line < targetLine, index < string.length {
            let lineRange = string.lineRange(for: NSRange(location: index, length: 0))
            index = NSMaxRange(lineRange)
            line += 1
        }
        let range = NSRange(location: min(index, string.length), length: 0)
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
    }

    private func applyFormatting(_ action: MarkdownFormatting.Action, in textView: NSTextView) {
        let selectedRange = textView.selectedRange()
        let nsString = textView.string as NSString
        guard selectedRange.location <= nsString.length else { return }
        let selected = nsString.substring(with: selectedRange)
        let replacement = MarkdownFormatting.apply(action, to: selected)
        if textView.shouldChangeText(in: selectedRange, replacementString: replacement) {
            textView.replaceCharacters(in: selectedRange, with: replacement)
            textView.didChangeText()
            let newRange = NSRange(location: selectedRange.location, length: (replacement as NSString).length)
            textView.setSelectedRange(newRange)
        }
    }

    private static func paragraphStyle() -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = 1.35
        return style
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NativeMarkdownTextView
        weak var textView: NSTextView?
        var isUpdatingFromSwiftUI = false
        var lastScrollToken: UUID?
        var lastFormatToken: UUID?

        init(_ parent: NativeMarkdownTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isUpdatingFromSwiftUI, let textView else { return }
            parent.text = textView.string
        }
    }
}
