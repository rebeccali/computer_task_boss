import Foundation
import XCTest
@testable import TaskBossCore

private final class MutableClock: @unchecked Sendable {
    var now: Date
    init(_ start: Date = Date(timeIntervalSince1970: 1_700_000_000)) {
        self.now = start
    }
    func advance(by seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}

final class TimerEngineTests: XCTestCase {
    @MainActor
    func testStartTickAndExpire() {
        let clock = MutableClock()
        let engine = TimerEngine(nowProvider: { clock.now }, autoScheduleTicks: false)

        var expiredTitle: String?
        engine.onExpired = { _, title in
            expiredTitle = title
        }

        let task = TaskItem(lineIndex: 0, title: "Deep work", isCompleted: false)
        engine.start(task: task, durationMinutes: 25)

        XCTAssertTrue(engine.state.isRunning)
        XCTAssertEqual(engine.remainingSeconds, 1500, accuracy: 0.01)

        clock.advance(by: 300)
        engine.tick()
        XCTAssertEqual(engine.remainingSeconds, 1200, accuracy: 0.01)
        XCTAssertEqual(engine.progress, 0.2, accuracy: 0.001)
        XCTAssertNil(expiredTitle)

        clock.advance(by: 1200)
        engine.tick()
        XCTAssertTrue(engine.state.isExpired)
        XCTAssertEqual(engine.remainingSeconds, 0)
        XCTAssertEqual(engine.progress, 1.0)
        XCTAssertEqual(expiredTitle, "Deep work")
    }

    @MainActor
    func testPauseAndResumePreservesRemainingTime() {
        let clock = MutableClock()
        let engine = TimerEngine(nowProvider: { clock.now }, autoScheduleTicks: false)

        engine.start(taskID: "t1", taskTitle: "Write docs", durationSeconds: 600)
        clock.advance(by: 120)
        engine.pause()

        XCTAssertTrue(engine.state.isPaused)
        XCTAssertEqual(engine.remainingSeconds, 480, accuracy: 0.01)

        clock.advance(by: 1000)
        engine.tick()
        XCTAssertTrue(engine.state.isPaused)
        XCTAssertEqual(engine.remainingSeconds, 480, accuracy: 0.01)

        engine.resume()
        XCTAssertTrue(engine.state.isRunning)
        clock.advance(by: 80)
        engine.tick()
        XCTAssertEqual(engine.remainingSeconds, 400, accuracy: 0.01)
    }

    @MainActor
    func testExtendRunningAndPausedTimerAddsMinutesWithoutResetting() {
        let clock = MutableClock()
        let engine = TimerEngine(nowProvider: { clock.now }, autoScheduleTicks: false)

        // Start 25m timer, advance 3m (22m left), then extend +10m -> must be 32m (1920s)
        engine.start(taskID: "t2", taskTitle: "Design review", durationSeconds: 1500)
        clock.advance(by: 180)
        engine.tick()
        XCTAssertEqual(engine.remainingSeconds, 1320, accuracy: 0.01)

        engine.extend(minutes: 10)
        XCTAssertTrue(engine.state.isRunning)
        XCTAssertEqual(engine.remainingSeconds, 1920, accuracy: 0.01)

        // Pause and extend +10m -> must stay paused with 42m (2520s)
        engine.pause()
        engine.extend(minutes: 10)
        XCTAssertTrue(engine.state.isPaused)
        XCTAssertEqual(engine.remainingSeconds, 2520, accuracy: 0.01)
    }

    @MainActor
    func testSnooze10And30MinutesFromExpiredState() {
        let clock = MutableClock()
        let engine = TimerEngine(nowProvider: { clock.now }, autoScheduleTicks: false)

        engine.start(taskID: "line-2", taskTitle: "Refactor parser", durationSeconds: 60)
        clock.advance(by: 65)
        engine.tick()
        XCTAssertTrue(engine.state.isExpired)

        engine.snooze(minutes: 10)
        XCTAssertTrue(engine.state.isRunning)
        XCTAssertEqual(engine.state.activeTaskTitle, "Refactor parser")
        XCTAssertEqual(engine.remainingSeconds, 600, accuracy: 0.01)

        engine.snooze(minutes: 30)
        XCTAssertTrue(engine.state.isRunning)
        XCTAssertEqual(engine.remainingSeconds, 1800, accuracy: 0.01)
    }

    func testTimerFormatterFormattingAndTruncation() {
        XCTAssertEqual(TimerFormatter.format(seconds: 0), "00:00")
        XCTAssertEqual(TimerFormatter.format(seconds: 59), "00:59")
        XCTAssertEqual(TimerFormatter.format(seconds: 1500), "25:00")
        XCTAssertEqual(TimerFormatter.format(seconds: 3661), "1:01:01")

        let shortLabel = TimerFormatter.menuBarLabel(taskTitle: "Inbox", remainingSeconds: 900)
        XCTAssertEqual(shortLabel, "Inbox  15:00")

        let longTitle = "This is a very long task title that should be truncated cleanly"
        let truncated = TimerFormatter.menuBarLabel(
            taskTitle: longTitle,
            remainingSeconds: 600,
            isPaused: true,
            maxTaskCharacters: 16
        )
        XCTAssertTrue(truncated.contains("…"))
        XCTAssertTrue(truncated.contains("⏸ 10:00"))

        XCTAssertEqual(
            TimerFormatter.menuBarLabel(taskTitle: longTitle, remainingSeconds: 900, maxTaskCharacters: 0),
            "15:00"
        )
        XCTAssertEqual(
            TimerFormatter.menuBarLabel(taskTitle: longTitle, remainingSeconds: 600, isPaused: true, maxTaskCharacters: 0),
            "⏸ 10:00"
        )
    }

    @MainActor
    func testShortenRunningAndPausedTimer() {
        let clock = MutableClock()
        let engine = TimerEngine(nowProvider: { clock.now }, autoScheduleTicks: false)
        let task = TaskItem(lineIndex: 0, title: "Write report", isCompleted: false)

        engine.start(task: task, durationMinutes: 25)
        clock.advance(by: 300) // 20 min left
        engine.tick()

        engine.shorten(minutes: 10)
        XCTAssertTrue(engine.state.isRunning)
        XCTAssertEqual(engine.remainingSeconds, 600, accuracy: 0.01)
        clock.advance(by: 599)
        engine.tick()
        XCTAssertTrue(engine.state.isRunning)
        clock.advance(by: 1)
        engine.tick()
        XCTAssertTrue(engine.state.isExpired)

        // Paused: never drops below the 1 minute floor.
        engine.start(task: task, durationMinutes: 5)
        engine.pause()
        engine.shorten(minutes: 10)
        XCTAssertTrue(engine.state.isPaused)
        XCTAssertEqual(engine.remainingSeconds, 60, accuracy: 0.01)

        // Already at the floor: no-op.
        engine.shorten(minutes: 10)
        XCTAssertEqual(engine.remainingSeconds, 60, accuracy: 0.01)

        // Idle: no-op.
        engine.stop()
        engine.shorten(minutes: 10)
        XCTAssertEqual(engine.state, .idle)
    }

    @MainActor
    func testSwitchTaskKeepsRemainingTime() {
        let clock = MutableClock()
        let engine = TimerEngine(nowProvider: { clock.now }, autoScheduleTicks: false)
        var segments: [(String, TimeInterval)] = []
        engine.onActiveSegmentFinished = { id, start, end in
            segments.append((id, end.timeIntervalSince(start)))
        }

        // Idle: nothing to carry over.
        XCTAssertFalse(engine.switchTask(taskID: "b", taskTitle: "B"))
        XCTAssertEqual(engine.state, .idle)

        engine.start(taskID: "a", taskTitle: "A", durationSeconds: 1500)
        clock.advance(by: 300)
        XCTAssertTrue(engine.switchTask(taskID: "b", taskTitle: "B"))
        XCTAssertEqual(engine.state.activeTaskID, "b")
        XCTAssertTrue(engine.state.isRunning)
        XCTAssertEqual(engine.remainingSeconds, 1200, accuracy: 0.01)
        XCTAssertEqual(segments.count, 1)
        XCTAssertEqual(segments.first?.0, "a")
        XCTAssertEqual(segments.first?.1 ?? 0, 300, accuracy: 0.01)

        // Paused: switching resumes with the same time left.
        clock.advance(by: 200)
        engine.pause()
        clock.advance(by: 1000)
        XCTAssertTrue(engine.switchTask(taskID: "c", taskTitle: "C"))
        XCTAssertTrue(engine.state.isRunning)
        XCTAssertEqual(engine.state.activeTaskTitle, "C")
        XCTAssertEqual(engine.remainingSeconds, 1000, accuracy: 0.01)

        // Expired: no time left to keep.
        clock.advance(by: 1000)
        engine.tick()
        XCTAssertTrue(engine.state.isExpired)
        XCTAssertFalse(engine.switchTask(taskID: "d", taskTitle: "D"))
    }
}
