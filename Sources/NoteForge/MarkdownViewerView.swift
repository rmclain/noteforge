import NoteForgeKit
import SwiftUI
import Textual

/// Native SwiftUI Markdown viewer backed by Textual (`StructuredText`).
/// Renders GitHub-flavored Markdown with syntax highlighting, tables, math,
/// and native text selection without WebKit startup overhead.
struct MarkdownViewerView: View {
    let analysis: MarkdownAnalysis
    let baseURL: URL?
    let onOpenURL: (URL) -> OpenURLAction.Result

    @AppStorage("noteforge.readerFontSize") private var fontSize: Double = 16
    @AppStorage("noteforge.readerFontFamily") private var fontFamilyRaw: String = ReaderFontFamily.sans.rawValue
    @AppStorage("noteforge.readingWidth") private var readingWidthRaw: String = ReadingWidth.comfortable.rawValue
    @AppStorage("noteforge.showFrontmatter") private var showFrontmatter: Bool = true

    private var fontFamily: ReaderFontFamily {
        ReaderFontFamily(rawValue: fontFamilyRaw) ?? .sans
    }

    private var readingWidth: ReadingWidth {
        ReadingWidth(rawValue: readingWidthRaw) ?? .comfortable
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                if showFrontmatter, let frontmatter = analysis.frontmatter, !frontmatter.entries.isEmpty {
                    FrontmatterCard(frontmatter: frontmatter)
                        .gridProbe("frontmatter", area: "reader", edge: "lead")
                }

                if analysis.bodyMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView(
                        "Empty Document",
                        systemImage: "doc.text",
                        description: Text("Press Command-E to start writing Markdown.")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Space.section)
                } else {
                    StructuredText(
                        markdown: analysis.bodyMarkdown,
                        baseURL: baseURL,
                        syntaxExtensions: [.math]
                    )
                    .font(.system(size: fontSize, design: fontFamily.design))
                    .textual.structuredTextStyle(.gitHub)
                    .textual.textSelection(.enabled)
                    .textual.overflowMode(.scroll)
                    .environment(\.openURL, OpenURLAction(handler: onOpenURL))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .gridProbe("body", area: "reader", edge: "lead")
                }
            }
            .frame(maxWidth: readingWidth.maxWidth, alignment: .leading)
            .padding(.horizontal, Space.xxl)
            .padding(.vertical, Space.xxl)
            .gridArea("reader", inset: Space.margin)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}

private struct FrontmatterCard: View {
    let frontmatter: Frontmatter

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            ForEach(frontmatter.entries) { entry in
                HStack(alignment: .firstTextBaseline, spacing: Space.md) {
                    Text(entry.key)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 72, alignment: .leading)
                    Text(entry.value)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.md)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}
