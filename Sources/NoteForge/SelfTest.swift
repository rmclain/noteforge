import AppKit
import Foundation
import NoteForgeKit
import SwiftData

/// Self-test for agents: runs NoteForge's real document, view-mode, folder,
/// and save/reload flows on a `/tmp` store, prints PASS or FAIL per check,
/// and quits cleanly with exit code 0 or 1.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a file in /tmp")
            finish(code: 1)
            return
        }

        Task {
            try? await Task.sleep(for: .seconds(0.4))

            check("default view mode is Reader", model.viewMode == .reader)
            check("welcome document has headings", !model.analysis.headings.isEmpty)

            // Prepare isolated temp workspace on disk.
            let tempDir = FileManager.default.temporaryDirectory
                .appending(path: "NoteForge-SelfTest-\(UUID().uuidString)", directoryHint: .isDirectory)
            defer { try? FileManager.default.removeItem(at: tempDir) }
            try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

            let sampleURL = tempDir.appending(path: "sample.md")
            let initialMarkdown = """
            ---
            title: SelfTest Note
            tags: [test, swift]
            ---

            # SelfTest Note

            - [x] Opened cleanly
            - [ ] Edited and saved
            """
            try? initialMarkdown.write(to: sampleURL, atomically: true, encoding: .utf8)

            model.openFile(at: sampleURL)
            check("opening file loads content", model.fileURL == sampleURL.standardizedFileURL)
            check("opening file parses frontmatter title", model.analysis.frontmatter?.title == "SelfTest Note")
            check("opening file keeps Reader mode by default", model.viewMode == .reader)
            check("opening file counts tasks", model.analysis.stats.taskCount == 2 && model.analysis.stats.completedTaskCount == 1)

            let recentsCount = (try? model.container.mainContext.fetchCount(FetchDescriptor<RecentDocument>())) ?? 0
            check("opening file records recent document", recentsCount >= 1)

            model.toggleReaderEditor()
            check("toggle switches Reader to Editor", model.viewMode == .editor)
            model.setViewMode(.split)
            check("setViewMode switches to Split", model.viewMode == .split)
            model.toggleReaderEditor()
            check("toggle from Split returns to Reader", model.viewMode == .reader)

            // Edit and save back to disk.
            model.content += "\n\n## Added Section\n"
            check("editing marks document dirty", model.isDirty)
            model.saveDocument()
            check("saving clears dirty state", !model.isDirty)
            let savedOnDisk = (try? String(contentsOf: sampleURL, encoding: .utf8)) ?? ""
            check("saved file contains new heading on disk", savedOnDisk.contains("## Added Section"))

            // Simulate external edit and reload.
            let externalText = "# Externally Updated\n\nFresh content.\n"
            try? externalText.write(to: sampleURL, atomically: true, encoding: .utf8)
            model.reloadFromDisk()
            check("reloadFromDisk updates content and headings", model.analysis.headings.first?.title == "Externally Updated")

            // Folder scanning.
            model.openFolder(at: tempDir)
            check("openFolder discovers sample.md", model.folderFiles.contains { $0.url == sampleURL.standardizedFileURL })

            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
