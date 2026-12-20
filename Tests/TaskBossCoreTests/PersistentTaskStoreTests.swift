import Foundation
import XCTest
@testable import TaskBossCore

private final class PersistentTestClock: @unchecked Sendable {
    var now: Date
    init(_ start: Date = Date(timeIntervalSince1970: 1_750_000_000)) {
        self.now = start
    }
    func advance(by seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}

final class PersistentTaskStoreTests: XCTestCase {
    @MainActor
    func testDefaultsIncludeGamingAndBrowsing() {
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("activity-defaults-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let store = PersistentTaskStore(fileURL: tempFile)
        XCTAssertEqual(store.persistentTasks.map(\.title), ["Gaming", "Browsing"])
        XCTAssertTrue(store.isPersistentTaskID(PersistentTask.gaming.id))
        XCTAssertTrue(store.isPersistentTaskID(PersistentTask.browsing.id))
        XCTAssertFalse(store.isPersistentTaskID("line-0"))
        XCTAssertEqual(store.formattedPast7Days(for: PersistentTask.gaming.id), "0.0 hrs")
    }

    @MainActor
    func testActivitySettingsDefaultWithNoSavedList() throws {
        let suite = "taskboss.activities.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(AppSettings(defaults: defaults).trackedActivities, [.gaming, .browsing])
    }

    @MainActor
    func testLoadLegacySettings() throws {
        let suite = "taskboss.activities.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // Old releases saved individual plist keys with no activity list.
        defaults.setPersistentDomain([
            "taskboss.markdownFilePath": "/tmp/old-tasks.md",
            "taskboss.triggerOnUnlock": false,
            "taskboss.defaultPresetMinutes": 45
        ], forName: suite)
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.markdownFilePath, "/tmp/old-tasks.md")
        XCTAssertFalse(settings.triggerOnUnlock)
        XCTAssertEqual(settings.defaultPresetMinutes, 45)
        XCTAssertEqual(settings.trackedActivities, [.gaming, .browsing])
    }

    @MainActor
    func testEditedActivitiesRoundTrip() throws {
        let suite = "taskboss.activities.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettings(defaults: defaults)
        let reading = PersistentTask(title: "Reading", iconName: "📚")
        settings.trackedActivities.append(reading)
        settings.trackedActivities[2].title = "Reading fiction"
        settings.trackedActivities[1].isEnabled = false
        settings.trackedActivities[0].isRemoved = true
        settings.trackedActivities.swapAt(0, 2)

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.trackedActivities, settings.trackedActivities)
        XCTAssertEqual(reloaded.trackedActivities.map(\.id), [reading.id, PersistentTask.browsing.id, PersistentTask.gaming.id])
        XCTAssertEqual(reloaded.trackedActivities.filter(\.isTracked).map(\.title), ["Reading fiction"])

        settings.trackedActivities = []
        XCTAssertEqual(AppSettings(defaults: defaults).trackedActivities, [])
    }

    @MainActor
    func testRenamingKeepsHistory() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("activity-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let clock = PersistentTestClock()
        let store = PersistentTaskStore(fileURL: file, nowProvider: { clock.now })
        var activity = PersistentTask.gaming
        store.recordSession(taskID: activity.id, startedAt: clock.now.addingTimeInterval(-3600), endedAt: clock.now)

        activity.title = "Video games"
        store.updateActivities([activity])
        XCTAssertEqual(store.taskItems.map(\.title), ["Video games"])
        let reloaded = PersistentTaskStore(persistentTasks: [activity], fileURL: file, nowProvider: { clock.now })
        XCTAssertEqual(reloaded.secondsInPast7Days(for: activity.id), 3600)
    }

    @MainActor
    func testRemovalKeepsLogDataForRestoredActivity() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("activity-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let clock = PersistentTestClock()
        let store = PersistentTaskStore(fileURL: file, nowProvider: { clock.now })
        var activity = PersistentTask.gaming
        store.recordSession(taskID: activity.id, startedAt: clock.now.addingTimeInterval(-1800), endedAt: clock.now)
        let original = try Data(contentsOf: file)

        activity.isRemoved = true
        store.updateActivities([activity])
        XCTAssertTrue(store.taskItems.isEmpty)
        let afterRemoval = try Data(contentsOf: file)
        XCTAssertEqual(afterRemoval, original)
        let reloaded = PersistentTaskStore(persistentTasks: [activity], fileURL: file, nowProvider: { clock.now })
        XCTAssertTrue(reloaded.taskItems.isEmpty)
        activity.isRemoved = false
        reloaded.updateActivities([activity])
        XCTAssertEqual(reloaded.taskItems.map(\.id), [activity.id])
        XCTAssertEqual(reloaded.secondsInPast7Days(for: activity.id), 1800)
    }

    @MainActor
    func testRolling7DayWindowBoundaryClampingAndFormatting() {
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("activity-window-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let clock = PersistentTestClock()
        let store = PersistentTaskStore(fileURL: tempFile, nowProvider: { clock.now })

        let now = clock.now
        let day: TimeInterval = 24 * 3600

        // 1. Session completely older than 7 days (8 days ago, 2 hours) -> excluded
        store.recordSession(
            taskID: PersistentTask.gaming.id,
            startedAt: now.addingTimeInterval(-8 * day),
            endedAt: now.addingTimeInterval(-8 * day + 2 * 3600)
        )

        // 2. Session straddling the 7-day boundary (starts 7d + 1h ago, ends 7d - 1.5h ago) -> counts 1.5 hrs
        store.recordSession(
            taskID: PersistentTask.gaming.id,
            startedAt: now.addingTimeInterval(-7 * day - 3600),
            endedAt: now.addingTimeInterval(-7 * day + 1.5 * 3600)
        )

        // 3. Session inside past 7 days (2 days ago, 5.0 hours) -> counts 5.0 hrs
        store.recordSession(
            taskID: PersistentTask.gaming.id,
            startedAt: now.addingTimeInterval(-2 * day),
            endedAt: now.addingTimeInterval(-2 * day + 5 * 3600)
        )

        // 4. Separate Browsing session (1 day ago, 2.25 hours)
        store.recordSession(
            taskID: PersistentTask.browsing.id,
            startedAt: now.addingTimeInterval(-1 * day),
            endedAt: now.addingTimeInterval(-1 * day + 2.25 * 3600)
        )

        XCTAssertEqual(store.hoursInPast7Days(for: PersistentTask.gaming.id), 6.5, accuracy: 0.001)
        XCTAssertEqual(store.formattedPast7Days(for: PersistentTask.gaming.id), "6.5 hrs")
        XCTAssertEqual(store.formattedPast7Days(for: PersistentTask.browsing.id), "2.2 hrs")

        // Verify disk persistence round-trip
        let reloaded = PersistentTaskStore(fileURL: tempFile, nowProvider: { clock.now })
        XCTAssertEqual(reloaded.formattedPast7Days(for: PersistentTask.gaming.id), "6.5 hrs")
    }

    @MainActor
    func testTimerEngineRecordsClampedActiveSegmentsOnly() {
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("activity-timer-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let clock = PersistentTestClock()
        let store = PersistentTaskStore(fileURL: tempFile, nowProvider: { clock.now })
        let engine = TimerEngine(nowProvider: { clock.now }, autoScheduleTicks: false)
        engine.onActiveSegmentFinished = { taskID, startedAt, endedAt in
            store.recordSession(taskID: taskID, startedAt: startedAt, endedAt: endedAt)
        }

        // Start 30-min Gaming session, run 10 min, pause for 60 min (must NOT count paused time),
        // resume, then sleep 5 hours past expiration (must clamp to remaining 20 min -> total 30 min = 0.5 hrs)
        engine.start(task: PersistentTask.gaming.asTaskItem, durationMinutes: 30)
        clock.advance(by: 600) // 10 min active
        engine.pause()
        XCTAssertEqual(store.secondsInPast7Days(for: PersistentTask.gaming.id), 600, accuracy: 0.1)

        clock.advance(by: 3600) // 60 min paused
        engine.resume()
        clock.advance(by: 5 * 3600) // laptop slept 5 hours past 20m remaining
        engine.tick()

        XCTAssertTrue(engine.state.isExpired)
        XCTAssertEqual(store.secondsInPast7Days(for: PersistentTask.gaming.id), 1800, accuracy: 0.1)
        XCTAssertEqual(store.formattedPast7Days(for: PersistentTask.gaming.id), "0.5 hrs")
    }
}
