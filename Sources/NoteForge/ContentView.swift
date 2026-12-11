import NoteForgeKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @State private var isDropTargeted = false

    var body: some View {
        @Bindable var model = model

        NavigationSplitView(columnVisibility: $model.columnVisibility) {
            SidebarPane()
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 360)
        } detail: {
            WorkspaceDetailPane()
        }
        .navigationTitle(model.documentTitle)
        .navigationSubtitle(subtitleText)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button("Open File", systemImage: "doc.badge.plus") {
                    model.presentOpenFilePanel()
                }
                .help("Open a Markdown file (Command-O)")
            }

            ToolbarItem(placement: .principal) {
                Picker("View Mode", selection: $model.viewMode) {
                    ForEach(ViewMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.symbol)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
                .help("Switch between Reader, Split, and Edit modes (Command-1 / 2 / 3)")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if model.isDirty {
                    Button("Save", systemImage: "square.and.arrow.down") {
                        model.saveDocument()
                    }
                    .help("Save changes (Command-S)")
                }

                Button("New Document", systemImage: "square.and.pencil") {
                    model.newDocument()
                }
                .help("Create a new Markdown document (Command-N)")
            }
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Palette.accent, lineWidth: 2)
                    .padding(Space.sm)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .noInitialFocus()
        .task {
            SeedData.insertIfRequested(into: model)
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }

    private var subtitleText: String {
        var parts: [String] = []
        if let fileURL = model.fileURL {
            parts.append(fileURL.deletingLastPathComponent().lastPathComponent)
        }
        if model.isDirty {
            parts.append("Edited")
        }
        return parts.joined(separator: " · ")
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let direct = item as? URL {
                url = direct
            } else {
                url = nil
            }
            guard let url else { return }
            Task { @MainActor in
                _ = model.handleDroppedURLs([url])
            }
        }
        return true
    }
}

// MARK: - Sidebar

private struct SidebarPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            Picker("Sidebar", selection: $model.sidebarTab) {
                ForEach(SidebarTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)

            Divider()

            switch model.sidebarTab {
            case .outline:
                OutlineSidebarList()
            case .files:
                FolderSidebarList()
            case .recents:
                RecentsSidebarList()
            }
        }
    }
}

private struct OutlineSidebarList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.analysis.headings.isEmpty {
            ContentUnavailableView(
                "No Headings",
                systemImage: "list.bullet.indent",
                description: Text("Add # headings to build an outline.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(model.analysis.headings) { heading in
                Button {
                    model.jumpToHeading(heading)
                } label: {
                    HStack(spacing: Space.xs) {
                        Text(heading.title)
                            .font(heading.level == 1 ? .subheadline.weight(.semibold) : .subheadline)
                            .foregroundStyle(heading.level <= 2 ? .primary : .secondary)
                            .lineLimit(1)
                        Spacer()
                        Text("L\(heading.line)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.leading, CGFloat(max(0, heading.level - 1) * 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.sidebar)
        }
    }
}

private struct FolderSidebarList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        if let folderURL = model.folderURL {
            VStack(spacing: 0) {
                HStack(spacing: Space.sm) {
                    Image(systemName: "folder")
                        .foregroundStyle(.secondary)
                    Text(folderURL.lastPathComponent)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        model.refreshFolder()
                    }
                    .buttonStyle(.borderless)
                    .labelStyle(.iconOnly)
                    .help("Refresh folder")
                    Button("Change Folder", systemImage: "folder.badge.plus") {
                        model.presentOpenFolderPanel()
                    }
                    .buttonStyle(.borderless)
                    .labelStyle(.iconOnly)
                    .help("Open another folder (Shift-Command-O)")
                }
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.sm)

                TextField("Filter files", text: $model.fileSearchQuery)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal, Space.md)
                    .padding(.bottom, Space.sm)

                Divider()

                if model.filteredFolderFiles.isEmpty {
                    ContentUnavailableView(
                        "No Markdown Files",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("No matching .md files in \(folderURL.lastPathComponent).")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(model.filteredFolderFiles) { entry in
                        Button {
                            model.openFile(at: entry.url)
                        } label: {
                            HStack(spacing: Space.sm) {
                                Image(systemName: "doc.text")
                                    .foregroundStyle(entry.url == model.fileURL ? Palette.accentText : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.name)
                                        .font(.subheadline)
                                        .fontWeight(entry.url == model.fileURL ? .semibold : .regular)
                                        .lineLimit(1)
                                    if entry.relativePath.contains("/") {
                                        Text(entry.relativePath)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.sidebar)
                }
            }
        } else {
            ContentUnavailableView {
                Label("No Folder Open", systemImage: "folder")
            } description: {
                Text("Browse all Markdown files in a folder.")
            } actions: {
                Button("Open Folder…") {
                    model.presentOpenFolderPanel()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct RecentsSidebarList: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \RecentDocument.lastOpenedAt, order: .reverse)
    private var recents: [RecentDocument]

    private var sortedRecents: [RecentDocument] {
        recents.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.lastOpenedAt > rhs.lastOpenedAt
        }
    }

    var body: some View {
        if sortedRecents.isEmpty {
            ContentUnavailableView {
                Label("No Recent Files", systemImage: "clock")
            } description: {
                Text("Files you open appear here.")
            } actions: {
                Button("Open File…") {
                    model.presentOpenFilePanel()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(sortedRecents) { doc in
                Button {
                    model.openFile(at: doc.fileURL)
                } label: {
                    HStack(spacing: Space.sm) {
                        Image(systemName: doc.isPinned ? "pin.fill" : "doc.text")
                            .foregroundStyle(doc.fileURL == model.fileURL ? Palette.accentText : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(doc.title)
                                .font(.subheadline)
                                .fontWeight(doc.fileURL == model.fileURL ? .semibold : .regular)
                                .lineLimit(1)
                            Text(doc.fileURL.deletingLastPathComponent().lastPathComponent)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(doc.isPinned ? "Unpin" : "Pin") { model.togglePin(doc) }
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([doc.fileURL])
                    }
                    Divider()
                    Button("Remove from Recents", role: .destructive) { model.removeRecent(doc) }
                }
            }
            .listStyle(.sidebar)
        }
    }
}

// MARK: - Detail Workspace

private struct WorkspaceDetailPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
            if model.externalChangePending {
                ExternalChangeBanner(
                    onReload: { model.reloadFromDisk() },
                    onDismiss: { model.dismissExternalChangeBanner() }
                )
                Divider()
            }

            if let errorMessage = model.errorMessage {
                ErrorBanner(message: errorMessage) {
                    model.errorMessage = nil
                }
                Divider()
            }

            switch model.viewMode {
            case .reader:
                MarkdownViewerView(
                    analysis: model.analysis,
                    baseURL: model.fileURL?.deletingLastPathComponent(),
                    onOpenURL: { model.handleLink($0) }
                )
            case .editor:
                MarkdownEditorView(
                    text: $model.content,
                    scrollTargetLine: model.editorScrollTargetLine,
                    scrollToken: model.editorScrollToken,
                    pendingFormatAction: model.pendingFormatAction,
                    pendingFormatToken: model.pendingFormatToken,
                    onFormat: { model.requestFormat($0) }
                )
            case .split:
                HSplitView {
                    MarkdownEditorView(
                        text: $model.content,
                        scrollTargetLine: model.editorScrollTargetLine,
                        scrollToken: model.editorScrollToken,
                        pendingFormatAction: model.pendingFormatAction,
                        pendingFormatToken: model.pendingFormatToken,
                        onFormat: { model.requestFormat($0) }
                    )
                    .frame(minWidth: 280)

                    MarkdownViewerView(
                        analysis: model.analysis,
                        baseURL: model.fileURL?.deletingLastPathComponent(),
                        onOpenURL: { model.handleLink($0) }
                    )
                    .frame(minWidth: 320)
                }
            }

            Divider()
            DocumentStatusBar(
                stats: model.analysis.stats,
                isDirty: model.isDirty,
                notice: model.statusNotice,
                mode: model.viewMode
            )
        }
    }
}

private struct ExternalChangeBanner: View {
    let onReload: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .foregroundStyle(Palette.accentText)
            Text("This file changed on disk while you have unsaved edits.")
                .font(.callout)
            Spacer()
            Button("Reload from Disk", action: onReload)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            Button("Keep Mine", action: onDismiss)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
        .background(.bar)
    }
}

private struct ErrorBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.callout)
                .lineLimit(2)
            Spacer()
            Button("Dismiss", action: onDismiss)
                .buttonStyle(.borderless)
                .controlSize(.small)
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
        .background(.bar)
    }
}

private struct DocumentStatusBar: View {
    let stats: DocumentStats
    let isDirty: Bool
    let notice: String?
    let mode: ViewMode

    var body: some View {
        HStack(spacing: Space.lg) {
            Text("\(stats.wordCount) words")
            if stats.readingTimeMinutes > 0 {
                Text("\(stats.readingTimeMinutes) min read")
            }
            Text("\(stats.lineCount) lines")
            if stats.taskCount > 0 {
                Text("\(stats.completedTaskCount)/\(stats.taskCount) tasks")
            }
            Spacer()
            if let notice {
                Text(notice)
                    .foregroundStyle(Palette.accentText)
            } else if isDirty {
                Text("Unsaved changes")
                    .foregroundStyle(.orange)
            } else {
                Text(mode.title)
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.xs)
        .background(.bar)
    }
}
