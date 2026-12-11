import Foundation

/// A Markdown file discovered in a folder or tracked in recents.
public struct MarkdownFileEntry: Identifiable, Hashable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public let relativePath: String
    public let modifiedAt: Date
    public let fileSize: Int64

    public init(url: URL, name: String, relativePath: String, modifiedAt: Date, fileSize: Int64) {
        self.url = url
        self.name = name
        self.relativePath = relativePath
        self.modifiedAt = modifiedAt
        self.fileSize = fileSize
    }
}

/// Scans folders for Markdown files and filters file lists.
public enum WorkspaceScanner {
    public static let supportedExtensions: Set<String> = [
        "md", "markdown", "mdown", "mkd", "mdx", "txt",
    ]

    public static let ignoredDirectories: Set<String> = [
        ".git", ".build", ".swiftpm", "node_modules", ".Trash", "DerivedData", ".forgedeck",
    ]

    public static func isMarkdownFile(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    /// Recursively lists Markdown files inside `folderURL`, sorted by relative path.
    public static func scanFolder(_ folderURL: URL, maxDepth: Int = 5) -> [MarkdownFileEntry] {
        let standardizedRoot = folderURL.standardizedFileURL
        let rootPath = standardizedRoot.path.hasSuffix("/")
            ? standardizedRoot.path
            : standardizedRoot.path + "/"

        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isHiddenKey, .contentModificationDateKey, .fileSizeKey,
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: standardizedRoot,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsPackageDescendants]
        ) else {
            return []
        }

        var results: [MarkdownFileEntry] = []
        for case let itemURL as URL in enumerator {
            let values = try? itemURL.resourceValues(forKeys: keys)
            let isDirectory = values?.isDirectory ?? false
            let name = itemURL.lastPathComponent

            if isDirectory {
                if ignoredDirectories.contains(name) || name.hasPrefix(".") || enumerator.level >= maxDepth {
                    enumerator.skipDescendants()
                }
                continue
            }

            guard isMarkdownFile(itemURL) else { continue }
            let standardizedItem = itemURL.standardizedFileURL
            let relative = standardizedItem.path.hasPrefix(rootPath)
                ? String(standardizedItem.path.dropFirst(rootPath.count))
                : name

            results.append(MarkdownFileEntry(
                url: standardizedItem,
                name: standardizedItem.deletingPathExtension().lastPathComponent,
                relativePath: relative,
                modifiedAt: values?.contentModificationDate ?? .distantPast,
                fileSize: Int64(values?.fileSize ?? 0)
            ))
        }

        return results.sorted { lhs, rhs in
            let lhsDepth = lhs.relativePath.split(separator: "/").count
            let rhsDepth = rhs.relativePath.split(separator: "/").count
            if lhsDepth != rhsDepth { return lhsDepth < rhsDepth }
            return lhs.relativePath.localizedStandardCompare(rhs.relativePath) == .orderedAscending
        }
    }

    /// Case-insensitive filter across file display name and relative path.
    public static func filter(_ entries: [MarkdownFileEntry], query: String) -> [MarkdownFileEntry] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return entries }
        return entries.filter { entry in
            entry.name.localizedCaseInsensitiveContains(needle)
                || entry.relativePath.localizedCaseInsensitiveContains(needle)
        }
    }
}
