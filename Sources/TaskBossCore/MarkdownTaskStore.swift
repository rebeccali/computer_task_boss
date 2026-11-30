import Combine
import Foundation

/// Manages loading, saving, and live-watching a Markdown file containing checkbox tasks.
@MainActor
public final class MarkdownTaskStore: ObservableObject {
    @Published public private(set) var tasks: [TaskItem] = []
    @Published public private(set) var lastError: String?
    @Published public private(set) var fileURL: URL

    private var document: MarkdownTaskDocument = MarkdownTaskDocument(markdown: "")
    private var directoryWatcher: DispatchSourceFileSystemObject?
    private var fileWatcher: DispatchSourceFileSystemObject?
    private var watchedFileDescriptor: Int32 = -1
    private var watchedDirectoryDescriptor: Int32 = -1
    private var lastLoadedModDate: Date?
    private var lastLoadedSize: UInt64?

    public init(fileURL: URL, createIfMissing: Bool = true, startWatching: Bool = true) {
        self.fileURL = fileURL
        if createIfMissing {
            ensureFileExists()
        }
        load()
        if startWatching {
            startFileWatchers()
        }
    }

    deinit {
        fileWatcher?.cancel()
        directoryWatcher?.cancel()
    }

    public var incompleteTasks: [TaskItem] {
        tasks.filter { !$0.isCompleted }
    }

    public var completedTasks: [TaskItem] {
        tasks.filter { $0.isCompleted }
    }

    public func updateFileURL(_ newURL: URL, createIfMissing: Bool = true) {
        guard newURL != fileURL else { return }
        stopFileWatchers()
        self.fileURL = newURL
        if createIfMissing {
            ensureFileExists()
        }
        load()
        startFileWatchers()
    }

    public func ensureFileExists() {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        do {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            if !fm.fileExists(atPath: fileURL.path) {
                let starter = MarkdownTaskDocument.starterMarkdown + "\n"
                try starter.write(to: fileURL, atomically: true, encoding: .utf8)
            }
        } catch {
            lastError = "Could not create task file: \(error.localizedDescription)"
        }
    }

    public func load() {
        do {
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            document = MarkdownTaskDocument(markdown: content)
            tasks = document.tasks
            lastError = nil
            updateFileMetadata()
        } catch {
            lastError = "Could not read task file: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func addTask(title: String) -> TaskItem? {
        guard let created = document.appendTask(title: title) else { return nil }
        saveDocument()
        return created
    }

    /// Toggles a task's completion status. Returns the new completion status (`true` = completed).
    @discardableResult
    public func toggleTask(_ task: TaskItem) -> Bool? {
        guard let nextState = document.toggleCompleted(at: task.lineIndex) else { return nil }
        saveDocument()
        return nextState
    }

    @discardableResult
    public func markCompleted(_ task: TaskItem) -> Bool {
        guard document.setCompleted(true, at: task.lineIndex) else { return false }
        saveDocument()
        return true
    }

    @discardableResult
    public func markCompleted(taskID: String) -> Bool {
        guard let task = tasks.first(where: { $0.id == taskID }) else { return false }
        return markCompleted(task)
    }

    @discardableResult
    public func deleteTask(_ task: TaskItem) -> Bool {
        guard document.removeTask(at: task.lineIndex) else { return false }
        saveDocument()
        return true
    }

    public func task(withID id: String) -> TaskItem? {
        tasks.first { $0.id == id }
    }

    // MARK: - Persistence & Watching

    private func saveDocument() {
        do {
            let serialized = document.serialize()
            try serialized.write(to: fileURL, atomically: true, encoding: .utf8)
            tasks = document.tasks
            lastError = nil
            updateFileMetadata()
            // Re-attach file watcher in case atomic write replaced the inode
            restartFileOnlyWatcher()
        } catch {
            lastError = "Could not save task file: \(error.localizedDescription)"
        }
    }

    private func updateFileMetadata() {
        if let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path) {
            lastLoadedModDate = attrs[.modificationDate] as? Date
            lastLoadedSize = attrs[.size] as? UInt64
        }
    }

    private func reloadIfChangedExternally() {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path) else {
            return
        }
        let modDate = attrs[.modificationDate] as? Date
        let size = attrs[.size] as? UInt64
        if modDate != lastLoadedModDate || size != lastLoadedSize {
            load()
        }
    }

    private func startFileWatchers() {
        restartFileOnlyWatcher()

        let dirPath = fileURL.deletingLastPathComponent().path
        let dirFD = open(dirPath, O_EVTONLY)
        guard dirFD >= 0 else { return }
        watchedDirectoryDescriptor = dirFD

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: dirFD,
            eventMask: [.write, .rename, .extend],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.reloadIfChangedExternally()
                self?.restartFileOnlyWatcher()
            }
        }
        source.setCancelHandler {
            close(dirFD)
        }
        source.resume()
        directoryWatcher = source
    }

    private func restartFileOnlyWatcher() {
        fileWatcher?.cancel()
        fileWatcher = nil
        watchedFileDescriptor = -1

        let fd = open(fileURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        watchedFileDescriptor = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .rename, .delete],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.reloadIfChangedExternally()
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        fileWatcher = source
    }

    private func stopFileWatchers() {
        fileWatcher?.cancel()
        fileWatcher = nil
        directoryWatcher?.cancel()
        directoryWatcher = nil
        watchedFileDescriptor = -1
        watchedDirectoryDescriptor = -1
    }
}
