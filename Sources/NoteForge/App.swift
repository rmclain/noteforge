import AppKit
import NoteForgeKit
import SwiftData
import SwiftUI

// NoteForge
//   NoteForge [file.md]            open the app (optionally loading a file or folder)
//   NoteForge --version            print app version and exit 0
//   APP_STORE=<file> NoteForge     use another database (tests, experiments)
//   APP_SNAPSHOT=<dir> NoteForge   save light/dark PNGs of every mode and Settings tab, then quit
//   APP_SEED=1 NoteForge           fill an empty /tmp store with sample recents (tools/snap.sh)
//   NoteForge --selftest           run the self-test on a /tmp store and quit with 0 or 1
//   APP_ACCENT=<id> NoteForge      run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 NoteForge           draw the 8 pt grid and the layout probes over the window

@main
struct NoteForgeApp: App {
    static let versionString: String = {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let build, !build.isEmpty, build != "__BUILD__" {
            return "NoteForge \(short) (\(build))"
        }
        return "NoteForge \(short)"
    }()

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel
    @ObservedObject private var menu = MenuState.shared

    init() {
        if CommandLine.arguments.contains("--version") {
            print(Self.versionString)
            exit(0)
        }
        let appModel = AppModel(container: Store.makeContainer())
        _model = State(initialValue: appModel)
        OpenFileBridge.shared.attach(model: appModel)

        // Open a file or folder passed as a positional CLI argument (ignoring flags/Apple defaults).
        let args = Array(CommandLine.arguments.dropFirst())
        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            if arg.hasPrefix("-") {
                // Skip flag value if it is an NSUserDefaults pair like -AppleShowScrollBars Always.
                if !arg.hasPrefix("--"), idx + 1 < args.count, !args[idx + 1].hasPrefix("-") {
                    idx += 2
                } else {
                    idx += 1
                }
                continue
            }
            let url = URL(fileURLWithPath: arg).standardizedFileURL
            if FileManager.default.fileExists(atPath: url.path) {
                appModel.openFile(at: url)
                break
            }
            idx += 1
        }
    }

    var body: some Scene {
        Window("NoteForge", id: "main") {
            ContentView()
                .environment(model)
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 760, minHeight: 480)
        }
        .modelContainer(model.container)
        .defaultSize(width: 1120, height: 740)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            NoteForgeCommands(model: model, menu: menu)
        }

        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

private struct NoteForgeCommands: Commands {
    let model: AppModel
    @ObservedObject var menu: MenuState

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Document") { model.newDocument() }
                .keyboardShortcut("n")
            Button("Open File…") { model.presentOpenFilePanel() }
                .keyboardShortcut("o")
            Button("Open Folder…") { model.presentOpenFolderPanel() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .saveItem) {
            Button("Save") { model.saveDocument() }
                .keyboardShortcut("s")
                .disabled(!menu.isDirty && menu.hasOpenFile)
            Button("Save As…") { model.saveDocumentAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            Divider()
            Button("Reload from Disk") { model.reloadFromDisk() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!menu.hasOpenFile)
            Button("Reveal in Finder") { model.revealInFinder() }
                .disabled(!menu.hasOpenFile)
        }

        CommandMenu("View") {
            Button("Reader Mode") { model.setViewMode(.reader) }
                .keyboardShortcut("1")
            Button("Split Mode") { model.setViewMode(.split) }
                .keyboardShortcut("2")
            Button("Editor Mode") { model.setViewMode(.editor) }
                .keyboardShortcut("3")
            Divider()
            Button("Toggle Reader / Editor") { model.toggleReaderEditor() }
                .keyboardShortcut("e")
        }

        CommandMenu("Format") {
            Button("Bold") { model.requestFormat(.bold) }
                .keyboardShortcut("b")
            Button("Italic") { model.requestFormat(.italic) }
                .keyboardShortcut("i")
            Button("Inline Code") { model.requestFormat(.inlineCode) }
                .keyboardShortcut("`")
            Button("Link") { model.requestFormat(.link) }
                .keyboardShortcut("k")
            Divider()
            Button("Heading 1") { model.requestFormat(.heading(1)) }
                .keyboardShortcut("1", modifiers: [.command, .option])
            Button("Heading 2") { model.requestFormat(.heading(2)) }
                .keyboardShortcut("2", modifiers: [.command, .option])
            Button("Heading 3") { model.requestFormat(.heading(3)) }
                .keyboardShortcut("3", modifiers: [.command, .option])
            Divider()
            Button("Bullet List") { model.requestFormat(.bulletList) }
            Button("Task List") { model.requestFormat(.taskList) }
            Button("Blockquote") { model.requestFormat(.blockquote) }
            Button("Code Block") { model.requestFormat(.codeBlock) }
        }
    }
}

/// Bridges AppKit `application(_:open:)` events from Finder / `open -a NoteForge`
/// into the SwiftUI `AppModel`, even if the event arrives before `AppModel` attaches.
@MainActor
final class OpenFileBridge {
    static let shared = OpenFileBridge()
    private weak var model: AppModel?
    private var pendingURLs: [URL] = []

    func attach(model: AppModel) {
        self.model = model
        if let first = pendingURLs.first {
            pendingURLs.removeAll()
            model.openFile(at: first)
        }
    }

    func open(urls: [URL]) {
        guard let first = urls.first else { return }
        if let model {
            model.openFile(at: first)
        } else {
            pendingURLs = [first]
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        OpenFileBridge.shared.open(urls: urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}

/// Where the recents store lives: ~/Library/Application Support/NoteForge/NoteForge.store
enum Store {
    /// True when APP_STORE points somewhere else (tests, snapshots, seed data).
    static var isOverridden: Bool {
        !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
    }

    static var url: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        let dir = URL.applicationSupportDirectory.appending(path: "NoteForge", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "NoteForge.store")
    }

    static func makeContainer() -> ModelContainer {
        do {
            return try ModelContainer(for: RecentDocument.self, configurations: ModelConfiguration(url: url))
        } catch {
            fatalError("Could not open the database at \(url.path): \(error)")
        }
    }
}
