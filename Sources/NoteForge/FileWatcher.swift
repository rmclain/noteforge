import Foundation

/// Watches a single file on disk for edits (including atomic save renames)
/// using DispatchSource with explicit `@Sendable` handlers for Swift 6 safety.
final class FileWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var fileDescriptor: Int32 = -1
    private var watchedURL: URL?
    private var handler: (@Sendable () -> Void)?
    private let queue = DispatchQueue(label: "com.noteforge.filewatcher", qos: .utility)

    isolated deinit {
        stop()
    }

    func watch(url: URL, onChange: @escaping @Sendable () -> Void) {
        stop()
        watchedURL = url
        handler = onChange
        arm(url: url, onChange: onChange)
    }

    func stop() {
        source?.cancel()
        source = nil
        fileDescriptor = -1
        watchedURL = nil
        handler = nil
    }

    private func arm(url: URL, onChange: @escaping @Sendable () -> Void) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        fileDescriptor = fd

        let dispatchSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib, .extend],
            queue: queue
        )

        dispatchSource.setEventHandler { @Sendable [weak self] in
            let flags = dispatchSource.data
            onChange()
            // Editors that save atomically replace the inode via rename/delete; re-arm on main actor.
            if flags.contains(.rename) || flags.contains(.delete) {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(120))
                    guard let self, let currentURL = self.watchedURL, let currentHandler = self.handler else { return }
                    self.watch(url: currentURL, onChange: currentHandler)
                }
            }
        }

        dispatchSource.setCancelHandler { @Sendable in
            close(fd)
        }

        source = dispatchSource
        dispatchSource.resume()
    }
}
