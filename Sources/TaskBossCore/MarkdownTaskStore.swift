import Combine
import Foundation

/// Manages loading, saving, and live-watching a Markdown file containing checkbox tasks.
@MainActor
public final class MarkdownTaskStore: ObservableObject {
    public nonisolated static let defaultMaxFileSizeBytes: UInt64 = 5 * 1024 * 1024 // 5 MB safety guard

    @Published public private(set) var tasks: [TaskItem] = []
    @Published public private(set) var lastError: String?
    @Published public private(set) var fileURL: URL

    private let maxFileSizeBytes: UInt64
    private var document: MarkdownTaskDocument = MarkdownTaskDocument(markdown: "")
    private var directoryWatcher: DispatchSourceFileSystemObject?
    private var fileWatcher: DispatchSourceFileSystemObject?
    private var dirDebounceWorkItem: DispatchWorkItem?
    private var lastLoadedModDate: Date?
    private var lastLoadedSize: UInt64?
    private var lastLoadedInode: UInt64?

    public init(
        fileURL: URL,
        createIfMissing: Bool = true,
        startWatching: Bool = true,
        maxFileSizeBytes: UInt64 = defaultMaxFileSizeBytes
    ) {
        self.fileURL = fileURL
        self.maxFileSizeBytes = maxFileSizeBytes
        if createIfMissing {
            ensureFileExists()
        }
        load()
        if startWatching {
            startFileWatchers()
        }
    }

    deinit {
        dirDebounceWorkItem?.cancel()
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
        lastLoadedInode = nil
        lastLoadedModDate = nil
        lastLoadedSize = nil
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
            let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
            if let fileSize = attrs[.size] as? UInt64, fileSize > maxFileSizeBytes {
                lastError = "Task file exceeds \(maxFileSizeBytes / (1024 * 1024)) MB limit (\(fileSize) bytes)."
                return
            }

            let content = try String(contentsOf: fileURL, encoding: .utf8)
            document = MarkdownTaskDocument(markdown: content)
            tasks = document.tasks
            lastError = nil
            updateFileMetadata(from: attrs)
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

    /// Toggles a task's completion status, reconciling by title if line indices shifted.
    /// Returns the new completion status (`true` = completed).
    @discardableResult
    public func toggleTask(_ task: TaskItem) -> Bool? {
        guard let resolved = document.findTask(id: task.id, fallbackTitle: task.title),
              let nextState = document.toggleCompleted(at: resolved.lineIndex)
        else {
            return nil
        }
        saveDocument()
        return nextState
    }

    @discardableResult
    public func markCompleted(_ task: TaskItem) -> Bool {
        guard let resolved = document.findTask(id: task.id, fallbackTitle: task.title),
              document.setCompleted(true, at: resolved.lineIndex)
        else {
            return false
        }
        saveDocument()
        return true
    }

    /// Marks a task completed, safely reconciling against shifted line indices via `fallbackTitle`.
    @discardableResult
    public func markCompleted(taskID: String, fallbackTitle: String? = nil) -> Bool {
        guard let resolved = document.findTask(id: taskID, fallbackTitle: fallbackTitle) else {
            return false
        }
        guard document.setCompleted(true, at: resolved.lineIndex) else { return false }
        saveDocument()
        return true
    }

    @discardableResult
    public func deleteTask(_ task: TaskItem) -> Bool {
        guard let resolved = document.findTask(id: task.id, fallbackTitle: task.title),
              document.removeTask(at: resolved.lineIndex)
        else {
            return false
        }
        saveDocument()
        return true
    }

    /// Removes every checkbox task from the file (completed and open). Returns how many were removed.
    @discardableResult
    public func clearAllTasks() -> Int {
        load()
        let removed = document.removeAllTasks()
        if removed > 0 {
            saveDocument()
        }
        return removed
    }

    public func reconcileTask(id: String, fallbackTitle: String?) -> TaskItem? {
        document.findTask(id: id, fallbackTitle: fallbackTitle)
    }

    public func task(withID id: String) -> TaskItem? {
        tasks.first { $0.id == id }
    }

    // MARK: - Persistence & Watching

    private func saveDocument() {
        do {
            let previousInode = lastLoadedInode
            let serialized = document.serialize()
            try serialized.write(to: fileURL, atomically: true, encoding: .utf8)
            tasks = document.tasks
            lastError = nil
            updateFileMetadata()
            if lastLoadedInode != previousInode {
                restartFileOnlyWatcher()
            }
        } catch {
            lastError = "Could not save task file: \(error.localizedDescription)"
        }
    }

    private func updateFileMetadata(from existingAttrs: [FileAttributeKey: Any]? = nil) {
        let attrs = existingAttrs ?? (try? FileManager.default.attributesOfItem(atPath: fileURL.path))
        if let attrs {
            lastLoadedModDate = attrs[.modificationDate] as? Date
            lastLoadedSize = attrs[.size] as? UInt64
            lastLoadedInode = attrs[.systemFileNumber] as? UInt64
        }
    }

    private func reloadIfChangedExternally() {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path) else {
            return
        }
        let modDate = attrs[.modificationDate] as? Date
        let size = attrs[.size] as? UInt64
        let inode = attrs[.systemFileNumber] as? UInt64

        let inodeChanged = (inode != lastLoadedInode)
        let contentChanged = (modDate != lastLoadedModDate || size != lastLoadedSize || inodeChanged)

        if contentChanged {
            load()
        }
        if inodeChanged {
            restartFileOnlyWatcher()
        }
    }

    private func scheduleDebouncedDirectoryCheck() {
        dirDebounceWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.reloadIfChangedExternally()
            }
        }
        dirDebounceWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: item)
    }

    private func startFileWatchers() {
        restartFileOnlyWatcher()

        let dirPath = fileURL.deletingLastPathComponent().path
        let dirFD = open(dirPath, O_EVTONLY)
        guard dirFD >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: dirFD,
            eventMask: [.write, .rename, .extend],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.scheduleDebouncedDirectoryCheck()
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

        let fd = open(fileURL.path, O_EVTONLY)
        guard fd >= 0 else { return }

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
        dirDebounceWorkItem?.cancel()
        dirDebounceWorkItem = nil
        fileWatcher?.cancel()
        fileWatcher = nil
        directoryWatcher?.cancel()
        directoryWatcher = nil
    }
}
