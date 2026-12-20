import Combine
import Foundation

/// A single recorded active time segment for a persistent task.
public struct ActivitySession: Codable, Equatable, Sendable {
    public let taskID: String
    public let startedAt: Date
    public let endedAt: Date

    public init(taskID: String, startedAt: Date, endedAt: Date) {
        self.taskID = taskID
        self.startedAt = startedAt
        self.endedAt = max(startedAt, endedAt)
    }

    public var durationSeconds: TimeInterval {
        max(0, endedAt.timeIntervalSince(startedAt))
    }
}

/// Definition of a persistent (never-completed) tracked task such as Gaming or Browsing.
public struct PersistentTask: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public var title: String
    public var iconName: String
    public var isEnabled: Bool
    public var isRemoved: Bool

    public var isTracked: Bool { isEnabled && !isRemoved }

    public init(
        id: String = "persistent-\(UUID().uuidString)",
        title: String,
        iconName: String = "",
        isEnabled: Bool = true,
        isRemoved: Bool = false
    ) {
        self.id = id
        self.title = title
        self.iconName = iconName
        self.isEnabled = isEnabled
        self.isRemoved = isRemoved
    }

    public var asTaskItem: TaskItem {
        TaskItem(
            id: id,
            lineIndex: -1,
            title: title,
            isCompleted: false,
            section: "Tracked",
            isPersistent: true
        )
    }

    public static let gaming = PersistentTask(
        id: "persistent-gaming",
        title: "Gaming",
        iconName: "gamecontroller.fill"
    )

    public static let browsing = PersistentTask(
        id: "persistent-browsing",
        title: "Browsing",
        iconName: "safari.fill"
    )

    public static let defaults: [PersistentTask] = [.gaming, .browsing]
}

/// Tracks and persists rolling 7-day usage time for configured tracked activities.
@MainActor
public final class PersistentTaskStore: ObservableObject {
    public static let rollingWindowSeconds: TimeInterval = 7 * 24 * 60 * 60
    public static let retentionWindowSeconds: TimeInterval = 30 * 24 * 60 * 60

    @Published public private(set) var persistentTasks: [PersistentTask]
    @Published public private(set) var sessions: [ActivitySession] = []

    private let fileURL: URL
    private let nowProvider: @Sendable () -> Date

    public nonisolated static var defaultStorageURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return appSupport
            .appendingPathComponent("TaskBoss", isDirectory: true)
            .appendingPathComponent("activity-log.json")
    }

    public init(
        persistentTasks: [PersistentTask] = PersistentTask.defaults,
        fileURL: URL = defaultStorageURL,
        nowProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.persistentTasks = persistentTasks.filter(\.isTracked)
        self.fileURL = fileURL
        self.nowProvider = nowProvider
        load()
    }

    /// Call after flushing any timer whose activity is about to stop being tracked.
    public func updateActivities(_ activities: [PersistentTask]) {
        persistentTasks = activities.filter(\.isTracked)
    }

    public func isPersistentTaskID(_ id: String) -> Bool {
        persistentTasks.contains { $0.id == id }
    }

    public func persistentTask(withID id: String) -> PersistentTask? {
        persistentTasks.first { $0.id == id }
    }

    public var taskItems: [TaskItem] {
        persistentTasks.map(\.asTaskItem)
    }

    /// Records a completed active time segment for a persistent task. Ignores non-persistent IDs or <1s segments.
    public func recordSession(taskID: String, startedAt: Date, endedAt: Date) {
        guard isPersistentTaskID(taskID) else { return }
        let duration = endedAt.timeIntervalSince(startedAt)
        guard duration >= 1.0 else { return }

        sessions.append(ActivitySession(taskID: taskID, startedAt: startedAt, endedAt: endedAt))
        pruneOldSessions()
        save()
    }

    /// Total seconds tracked for `taskID` within the rolling past 7 days `[now - 7d, now]`.
    /// Clamps sessions that partially straddle the 7-day boundary.
    public func secondsInPast7Days(for taskID: String, extraActiveSeconds: TimeInterval = 0) -> TimeInterval {
        let now = nowProvider()
        let windowStart = now.addingTimeInterval(-Self.rollingWindowSeconds)

        var total: TimeInterval = 0
        for session in sessions where session.taskID == taskID {
            let effectiveStart = max(session.startedAt, windowStart)
            let effectiveEnd = min(session.endedAt, now)
            if effectiveEnd > effectiveStart {
                total += effectiveEnd.timeIntervalSince(effectiveStart)
            }
        }
        return total + max(0, extraActiveSeconds)
    }

    public func hoursInPast7Days(for taskID: String, extraActiveSeconds: TimeInterval = 0) -> Double {
        secondsInPast7Days(for: taskID, extraActiveSeconds: extraActiveSeconds) / 3600.0
    }

    public func formattedPast7Days(for taskID: String, extraActiveSeconds: TimeInterval = 0) -> String {
        Self.formatHours(seconds: secondsInPast7Days(for: taskID, extraActiveSeconds: extraActiveSeconds))
    }

    /// Formats a duration in seconds as hours to one decimal place (e.g., `6.5 hrs`, `0.0 hrs`).
    public static func formatHours(seconds: TimeInterval) -> String {
        let hours = max(0, seconds) / 3600.0
        return String(format: "%.1f hrs", hours)
    }

    // MARK: - Persistence

    public func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            sessions = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([ActivitySession].self, from: data) {
            sessions = decoded
        }
    }

    private func pruneOldSessions() {
        let cutoff = nowProvider().addingTimeInterval(-Self.retentionWindowSeconds)
        sessions.removeAll { $0.endedAt < cutoff }
    }

    private func save() {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        do {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(sessions)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Non-fatal: keep in-memory sessions intact if disk write fails
        }
    }
}
