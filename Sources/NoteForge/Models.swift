import AppKit
import Foundation
import NoteForgeKit
import Observation
import SwiftData
import SwiftUI

/// A recently opened Markdown file remembered across launches.
@Model
final class RecentDocument {
    var uid: UUID = UUID()
    var path: String = ""
    var title: String = ""
    var lastOpenedAt: Date = Date.now
    var isPinned: Bool = false

    init(path: String, title: String, lastOpenedAt: Date = .now, isPinned: Bool = false) {
        self.uid = UUID()
        self.path = path
        self.title = title
        self.lastOpenedAt = lastOpenedAt
        self.isPinned = isPinned
    }

    var fileURL: URL { URL(fileURLWithPath: path) }
}

/// Primary workspace display modes. Viewer (`reader`) is always the default.
enum ViewMode: String, CaseIterable, Identifiable {
    case reader
    case split
    case editor

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reader: "Reader"
        case .split: "Split"
        case .editor: "Edit"
        }
    }

    var symbol: String {
        switch self {
        case .reader: "doc.richtext"
        case .split: "rectangle.split.2x1"
        case .editor: "pencil.line"
        }
    }
}

/// Tabs inside the collapsible left sidebar.
enum SidebarTab: String, CaseIterable, Identifiable {
    case outline
    case files
    case recents

    var id: String { rawValue }

    var title: String {
        switch self {
        case .outline: "Outline"
        case .files: "Folder"
        case .recents: "Recents"
        }
    }

    var symbol: String {
        switch self {
        case .outline: "list.bullet.indent"
        case .files: "folder"
        case .recents: "clock"
        }
    }
}

/// Typography family choices for Reader mode.
enum ReaderFontFamily: String, CaseIterable, Identifiable {
    case sans
    case serif
    case mono

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sans: "System Sans"
        case .serif: "New York Serif"
        case .mono: "SF Mono"
        }
    }

    var design: Font.Design {
        switch self {
        case .sans: .default
        case .serif: .serif
        case .mono: .monospaced
        }
    }
}

/// Reading column width options for Reader mode (all multiples of 4).
enum ReadingWidth: String, CaseIterable, Identifiable {
    case compact
    case comfortable
    case wide
    case full

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: "Compact (640 pt)"
        case .comfortable: "Comfortable (760 pt)"
        case .wide: "Wide (920 pt)"
        case .full: "Full Width"
        }
    }

    var maxWidth: CGFloat {
        switch self {
        case .compact: 640
        case .comfortable: 760
        case .wide: 920
        case .full: .infinity
        }
    }
}

/// Mirrors state that SwiftUI `Commands` need so menu items stay reliably updated.
@MainActor
final class MenuState: ObservableObject {
    static let shared = MenuState()
    @Published var viewMode: ViewMode = .reader
    @Published var hasOpenFile: Bool = false
    @Published var isDirty: Bool = false
    @Published var canRevert: Bool = false
    @Published var isEditing: Bool = false
}

/// Observable application model coordinating the active Markdown document,
/// folder browser, recents history, live file watching, and editor actions.
@Observable
final class AppModel {
    let container: ModelContainer

    // Active document state
    var fileURL: URL? {
        didSet { syncMenuState() }
    }
    var content: String = "" {
        didSet {
            if content != oldValue {
                reanalyze()
                syncMenuState()
            }
        }
    }
    private(set) var savedContent: String = "" {
        didSet { syncMenuState() }
    }
    private(set) var analysis: MarkdownAnalysis = MarkdownAnalyzer.analyze("")

    // Workspace & UI state
    var viewMode: ViewMode = .reader {
        didSet { syncMenuState() }
    }
    var sidebarTab: SidebarTab = .outline
    var columnVisibility: NavigationSplitViewVisibility = .automatic
    var settingsTab: SettingsTab = .general

    // Folder browsing state
    var folderURL: URL?
    var folderFiles: [MarkdownFileEntry] = []
    var fileSearchQuery: String = ""

    // External change & editor bridge hooks
    var externalChangePending: Bool = false
    var statusNotice: String?
    var errorMessage: String?
    var editorScrollTargetLine: Int?
    var editorScrollToken: UUID = UUID()
    var pendingFormatAction: MarkdownFormatting.Action?
    var pendingFormatToken: UUID = UUID()

    @ObservationIgnored private let fileWatcher = FileWatcher()
    @ObservationIgnored private var suppressWatcherUntil: Date = .distantPast
    @ObservationIgnored private var noticeClearTask: Task<Void, Never>?

    var isDirty: Bool { content != savedContent }

    var documentTitle: String {
        if let fileURL {
            return fileURL.lastPathComponent
        }
        return MarkdownAnalyzer.displayTitle(for: content)
    }

    var filteredFolderFiles: [MarkdownFileEntry] {
        WorkspaceScanner.filter(folderFiles, query: fileSearchQuery)
    }

    init(container: ModelContainer) {
        self.container = container
        let defaultModeRaw = UserDefaults.standard.string(forKey: "noteforge.defaultMode") ?? ViewMode.reader.rawValue
        self.viewMode = ViewMode(rawValue: defaultModeRaw) ?? .reader
        loadWelcomeDocument()
        syncMenuState()
    }

    func loadWelcomeDocument() {
        let welcome = SeedData.welcomeMarkdown
        fileWatcher.stop()
        fileURL = nil
        savedContent = welcome
        content = welcome
        externalChangePending = false
        errorMessage = nil
    }

    func newDocument() {
        fileWatcher.stop()
        let template = "# Untitled\n\n"
        fileURL = nil
        savedContent = template
        content = template
        externalChangePending = false
        errorMessage = nil
        viewMode = .editor
        showNotice("New document")
    }

    func toggleReaderEditor() {
        switch viewMode {
        case .reader:
            viewMode = .editor
        case .editor, .split:
            viewMode = .reader
        }
    }

    func setViewMode(_ mode: ViewMode) {
        viewMode = mode
    }

    func requestFormat(_ action: MarkdownFormatting.Action) {
        if viewMode == .reader {
            viewMode = .editor
        }
        pendingFormatAction = action
        pendingFormatToken = UUID()
    }

    func jumpToHeading(_ heading: HeadingItem) {
        editorScrollTargetLine = heading.line
        editorScrollToken = UUID()
    }

    // MARK: - File Operations

    func openFile(at url: URL) {
        let standardized = url.standardizedFileURL
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDir), isDir.boolValue {
            openFolder(at: standardized)
            return
        }

        do {
            let text = try String(contentsOf: standardized, encoding: .utf8)
            fileURL = standardized
            savedContent = text
            content = text
            externalChangePending = false
            errorMessage = nil
            recordRecent(url: standardized, content: text)
            startWatching(standardized)
            if folderURL == nil {
                let parent = standardized.deletingLastPathComponent()
                folderURL = parent
                refreshFolder()
            }
            // Respect the user's preferred default mode (viewer by default).
            let defaultModeRaw = UserDefaults.standard.string(forKey: "noteforge.defaultMode") ?? ViewMode.reader.rawValue
            if let preferred = ViewMode(rawValue: defaultModeRaw) {
                viewMode = preferred
            }
        } catch {
            errorMessage = "Could not open \(standardized.lastPathComponent): \(error.localizedDescription)"
        }
    }

    func openFolder(at url: URL) {
        let standardized = url.standardizedFileURL
        folderURL = standardized
        refreshFolder()
        sidebarTab = .files
        columnVisibility = .all
        if fileURL == nil, let first = folderFiles.first {
            openFile(at: first.url)
        }
    }

    func refreshFolder() {
        guard let folderURL else {
            folderFiles = []
            return
        }
        folderFiles = WorkspaceScanner.scanFolder(folderURL)
    }

    func saveDocument() {
        guard let fileURL else {
            saveDocumentAs()
            return
        }
        write(content, to: fileURL)
    }

    func saveDocumentAs() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = fileURL?.lastPathComponent ?? "\(MarkdownAnalyzer.slugify(documentTitle)).md"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let targetURL = panel.url else { return }
        write(content, to: targetURL)
        fileURL = targetURL.standardizedFileURL
        recordRecent(url: targetURL.standardizedFileURL, content: content)
        startWatching(targetURL.standardizedFileURL)
        refreshFolder()
    }

    func presentOpenFilePanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.title = "Open Markdown File or Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openFile(at: url)
    }

    func presentOpenFolderPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.title = "Open Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openFolder(at: url)
    }

    func reloadFromDisk() {
        guard let fileURL else { return }
        do {
            let text = try String(contentsOf: fileURL, encoding: .utf8)
            savedContent = text
            content = text
            externalChangePending = false
            errorMessage = nil
            showNotice("Reloaded from disk")
        } catch {
            errorMessage = "Could not reload \(fileURL.lastPathComponent): \(error.localizedDescription)"
        }
    }

    func dismissExternalChangeBanner() {
        externalChangePending = false
    }

    func revealInFinder() {
        guard let fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    func handleDroppedURLs(_ urls: [URL]) -> Bool {
        guard let first = urls.first else { return false }
        openFile(at: first)
        return true
    }

    func handleLink(_ url: URL) -> OpenURLAction.Result {
        if url.isFileURL {
            if WorkspaceScanner.isMarkdownFile(url), FileManager.default.fileExists(atPath: url.path) {
                openFile(at: url)
                return .handled
            }
        }
        // Handle relative links against the current file's directory.
        if url.scheme == nil, let baseDir = fileURL?.deletingLastPathComponent() {
            let resolved = baseDir.appending(path: url.path).standardizedFileURL
            if WorkspaceScanner.isMarkdownFile(resolved), FileManager.default.fileExists(atPath: resolved.path) {
                openFile(at: resolved)
                return .handled
            }
        }
        return .systemAction
    }

    // MARK: - Recents (SwiftData)

    func recordRecent(url: URL, content: String) {
        let context = container.mainContext
        let targetPath = url.standardizedFileURL.path
        let title = MarkdownAnalyzer.displayTitle(for: content, fileURL: url)
        let descriptor = FetchDescriptor<RecentDocument>(
            predicate: #Predicate { $0.path == targetPath }
        )
        if let existing = (try? context.fetch(descriptor))?.first {
            existing.title = title
            existing.lastOpenedAt = .now
        } else {
            context.insert(RecentDocument(path: targetPath, title: title))
        }
        try? context.save()
    }

    func togglePin(_ doc: RecentDocument) {
        doc.isPinned.toggle()
        try? container.mainContext.save()
    }

    func removeRecent(_ doc: RecentDocument) {
        container.mainContext.delete(doc)
        try? container.mainContext.save()
    }

    // MARK: - Internals

    private func write(_ text: String, to url: URL) {
        do {
            suppressWatcherUntil = Date.now.addingTimeInterval(0.75)
            try text.write(to: url, atomically: true, encoding: .utf8)
            savedContent = text
            externalChangePending = false
            errorMessage = nil
            showNotice("Saved")
            startWatching(url)
        } catch {
            errorMessage = "Could not save \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    private func startWatching(_ url: URL) {
        fileWatcher.watch(url: url) { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleDiskChange(for: url)
            }
        }
    }

    private func handleDiskChange(for url: URL) {
        guard fileURL == url else { return }
        if Date.now < suppressWatcherUntil { return }
        guard let diskText = try? String(contentsOf: url, encoding: .utf8) else { return }
        guard diskText != savedContent else { return }

        if isDirty {
            externalChangePending = true
        } else {
            savedContent = diskText
            content = diskText
            externalChangePending = false
            showNotice("Updated from disk")
        }
    }

    private func reanalyze() {
        analysis = MarkdownAnalyzer.analyze(content)
    }

    private func syncMenuState() {
        let menu = MenuState.shared
        menu.viewMode = viewMode
        menu.hasOpenFile = fileURL != nil
        menu.isDirty = isDirty
        menu.canRevert = fileURL != nil && isDirty
        menu.isEditing = viewMode != .reader
    }

    private func showNotice(_ text: String) {
        statusNotice = text
        noticeClearTask?.cancel()
        noticeClearTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            if statusNotice == text {
                statusNotice = nil
            }
        }
    }
}
