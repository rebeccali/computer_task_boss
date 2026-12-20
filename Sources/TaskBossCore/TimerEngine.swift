import Combine
import Foundation

public enum TimerState: Equatable, Sendable {
    case idle
    case running(taskID: String, taskTitle: String, endDate: Date, totalDuration: TimeInterval)
    case paused(taskID: String, taskTitle: String, remaining: TimeInterval, totalDuration: TimeInterval)
    case expired(taskID: String, taskTitle: String, totalDuration: TimeInterval)

    public var activeTaskID: String? {
        switch self {
        case .idle: return nil
        case .running(let id, _, _, _), .paused(let id, _, _, _), .expired(let id, _, _): return id
        }
    }

    public var activeTaskTitle: String? {
        switch self {
        case .idle: return nil
        case .running(_, let title, _, _), .paused(_, let title, _, _), .expired(_, let title, _): return title
        }
    }

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    public var isPaused: Bool {
        if case .paused = self { return true }
        return false
    }

    public var isExpired: Bool {
        if case .expired = self { return true }
        return false
    }

    public var isActiveOrPaused: Bool {
        isRunning || isPaused
    }
}

public enum TimerFormatter {
    /// Formats remaining seconds as `MM:SS` (or `H:MM:SS` for >= 1 hour).
    public static func format(seconds: TimeInterval) -> String {
        let clamped = max(0, Int(ceil(seconds)))
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        } else {
            return String(format: "%02d:%02d", minutes, secs)
        }
    }

    /// Formats a concise menu bar string showing the active task and countdown.
    public static func menuBarLabel(
        taskTitle: String,
        remainingSeconds: TimeInterval,
        isPaused: Bool = false,
        maxTaskCharacters: Int = 26
    ) -> String {
        let timeStr = format(seconds: remainingSeconds)
        // maxTaskCharacters <= 0 means a compact, timer-only label.
        guard maxTaskCharacters > 0 else {
            return isPaused ? "⏸ \(timeStr)" : timeStr
        }
        let trimmed = taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle: String
        if trimmed.count > maxTaskCharacters {
            displayTitle = String(trimmed.prefix(maxTaskCharacters - 1)) + "…"
        } else {
            displayTitle = trimmed
        }
        return isPaused ? "\(displayTitle)  ⏸ \(timeStr)" : "\(displayTitle)  \(timeStr)"
    }
}

/// Wall-clock-accurate countdown timer engine with pause, resume, extend, snooze, and active segment tracking.
@MainActor
public final class TimerEngine: ObservableObject {
    @Published public private(set) var state: TimerState = .idle
    @Published public private(set) var remainingSeconds: TimeInterval = 0
    @Published public private(set) var progress: Double = 0

    public var onExpired: ((_ taskID: String, _ taskTitle: String) -> Void)?
    /// Fires whenever an active running segment finishes (pause, stop, task switch, or expiration),
    /// with `endedAt` clamped to `endDate` so long sleeps don't inflate tracked time.
    public var onActiveSegmentFinished: ((_ taskID: String, _ startedAt: Date, _ endedAt: Date) -> Void)?

    private let nowProvider: @Sendable () -> Date
    private var tickTimer: Timer?
    private let autoScheduleTicks: Bool
    private var activeSegmentStartDate: Date?

    public init(
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        autoScheduleTicks: Bool = true
    ) {
        self.nowProvider = nowProvider
        self.autoScheduleTicks = autoScheduleTicks
    }

    deinit {
        tickTimer?.invalidate()
    }

    /// Live uncommitted elapsed seconds for `taskID` if it is currently running.
    public func currentUncommittedElapsedSeconds(for taskID: String) -> TimeInterval {
        guard case .running(let activeID, _, let endDate, _) = state,
              activeID == taskID,
              let segStart = activeSegmentStartDate
        else {
            return 0
        }
        let effectiveNow = min(nowProvider(), endDate)
        return max(0, effectiveNow.timeIntervalSince(segStart))
    }

    public func start(task: TaskItem, durationMinutes: Int) {
        start(taskID: task.id, taskTitle: task.title, durationSeconds: TimeInterval(max(1, durationMinutes) * 60))
    }

    public func start(taskID: String, taskTitle: String, durationSeconds: TimeInterval) {
        flushActiveSegmentIfRunning()

        let now = nowProvider()
        let clamped = max(1, durationSeconds)
        let endDate = now.addingTimeInterval(clamped)
        activeSegmentStartDate = now
        state = .running(taskID: taskID, taskTitle: taskTitle, endDate: endDate, totalDuration: clamped)
        remainingSeconds = clamped
        progress = 0
        startTickingIfNeeded()
    }

    public func pause() {
        guard case .running(let taskID, let taskTitle, let endDate, let total) = state else { return }
        flushActiveSegmentIfRunning()
        stopTicking()
        let remaining = max(0, endDate.timeIntervalSince(nowProvider()))
        state = .paused(taskID: taskID, taskTitle: taskTitle, remaining: remaining, totalDuration: total)
        remainingSeconds = remaining
        progress = total > 0 ? min(1, max(0, 1 - (remaining / total))) : 1
    }

    public func resume() {
        guard case .paused(let taskID, let taskTitle, let remaining, let total) = state else { return }
        let now = nowProvider()
        let clamped = max(1, remaining)
        let endDate = now.addingTimeInterval(clamped)
        activeSegmentStartDate = now
        state = .running(taskID: taskID, taskTitle: taskTitle, endDate: endDate, totalDuration: total)
        remainingSeconds = clamped
        startTickingIfNeeded()
    }

    /// Adds `minutes` to an active (running or paused) timer without losing existing remaining time.
    /// If the timer is expired, behaves like `snooze(minutes:)`.
    public func extend(minutes: Int) {
        let delta = TimeInterval(max(1, minutes) * 60)
        switch state {
        case .idle:
            return
        case .running(let taskID, let taskTitle, let endDate, let total):
            let now = nowProvider()
            let baseEnd = max(endDate, now)
            let newEnd = baseEnd.addingTimeInterval(delta)
            let newTotal = total + delta
            let remaining = max(0, newEnd.timeIntervalSince(now))
            state = .running(taskID: taskID, taskTitle: taskTitle, endDate: newEnd, totalDuration: newTotal)
            remainingSeconds = remaining
            progress = newTotal > 0 ? min(1, max(0, 1 - (remaining / newTotal))) : 0
        case .paused(let taskID, let taskTitle, let remaining, let total):
            let newRemaining = remaining + delta
            let newTotal = total + delta
            state = .paused(taskID: taskID, taskTitle: taskTitle, remaining: newRemaining, totalDuration: newTotal)
            remainingSeconds = newRemaining
            progress = newTotal > 0 ? min(1, max(0, 1 - (newRemaining / newTotal))) : 0
        case .expired:
            snooze(minutes: minutes)
        }
    }

    /// Moves the current countdown to a different task, keeping the time left (and total) as-is.
    /// A paused timer resumes. Time so far is credited to the previous task.
    /// Returns false (and does nothing) when idle or expired, where there is no time to carry over.
    @discardableResult
    public func switchTask(taskID: String, taskTitle: String) -> Bool {
        let now = nowProvider()
        switch state {
        case .idle, .expired:
            return false
        case .running(_, _, let endDate, let total):
            flushActiveSegmentIfRunning()
            activeSegmentStartDate = now
            state = .running(taskID: taskID, taskTitle: taskTitle, endDate: endDate, totalDuration: total)
            tick()
            return true
        case .paused(_, _, let remaining, let total):
            let clamped = max(1, remaining)
            activeSegmentStartDate = now
            state = .running(taskID: taskID, taskTitle: taskTitle, endDate: now.addingTimeInterval(clamped), totalDuration: total)
            remainingSeconds = clamped
            startTickingIfNeeded()
            return true
        }
    }

    /// Removes `minutes` from an active (running or paused) timer. Remaining time never drops below
    /// `minimumRemainingSeconds`, so shortening never ends the timer outright. No-op when idle or expired.
    public func shorten(minutes: Int, minimumRemainingSeconds: TimeInterval = 60) {
        let delta = TimeInterval(max(1, minutes) * 60)
        let floor = max(1, minimumRemainingSeconds)
        switch state {
        case .idle, .expired:
            return
        case .running(let taskID, let taskTitle, let endDate, let total):
            let now = nowProvider()
            let currentRemaining = max(0, endDate.timeIntervalSince(now))
            guard currentRemaining > floor else { return }
            let newRemaining = max(floor, currentRemaining - delta)
            let removed = currentRemaining - newRemaining
            let newEnd = now.addingTimeInterval(newRemaining)
            let newTotal = max(newRemaining, total - removed)
            state = .running(taskID: taskID, taskTitle: taskTitle, endDate: newEnd, totalDuration: newTotal)
            remainingSeconds = newRemaining
            progress = newTotal > 0 ? min(1, max(0, 1 - (newRemaining / newTotal))) : 0
        case .paused(let taskID, let taskTitle, let remaining, let total):
            guard remaining > floor else { return }
            let newRemaining = max(floor, remaining - delta)
            let removed = remaining - newRemaining
            let newTotal = max(newRemaining, total - removed)
            state = .paused(taskID: taskID, taskTitle: taskTitle, remaining: newRemaining, totalDuration: newTotal)
            remainingSeconds = newRemaining
            progress = newTotal > 0 ? min(1, max(0, 1 - (newRemaining / newTotal))) : 0
        }
    }

    /// Starts a fresh snooze countdown of `minutes` (e.g., 10 or 30 minutes) for the current/expired task.
    public func snooze(minutes: Int) {
        guard let taskID = state.activeTaskID, let taskTitle = state.activeTaskTitle else { return }
        let seconds = TimeInterval(max(1, minutes) * 60)
        start(taskID: taskID, taskTitle: taskTitle, durationSeconds: seconds)
    }

    /// Updates a renamed task without interrupting its countdown or active segment.
    public func renameActiveTask(to title: String) {
        guard title != state.activeTaskTitle else { return }
        switch state {
        case .idle:
            break
        case .running(let id, _, let endDate, let total):
            state = .running(taskID: id, taskTitle: title, endDate: endDate, totalDuration: total)
        case .paused(let id, _, let remaining, let total):
            state = .paused(taskID: id, taskTitle: title, remaining: remaining, totalDuration: total)
        case .expired(let id, _, let total):
            state = .expired(taskID: id, taskTitle: title, totalDuration: total)
        }
    }

    public func stop() {
        flushActiveSegmentIfRunning()
        stopTicking()
        state = .idle
        remainingSeconds = 0
        progress = 0
    }

    /// Evaluates current wall clock against `endDate`. Safe to call directly in tests or on wake.
    public func tick() {
        guard case .running(let taskID, let taskTitle, let endDate, let total) = state else { return }
        let now = nowProvider()
        let remaining = endDate.timeIntervalSince(now)
        if remaining <= 0 {
            flushActiveSegmentIfRunning(clampedEnd: endDate)
            stopTicking()
            remainingSeconds = 0
            progress = 1
            state = .expired(taskID: taskID, taskTitle: taskTitle, totalDuration: total)
            onExpired?(taskID, taskTitle)
        } else {
            remainingSeconds = remaining
            progress = total > 0 ? min(1, max(0, 1 - (remaining / total))) : 0
        }
    }

    private func flushActiveSegmentIfRunning(clampedEnd: Date? = nil) {
        guard case .running(let taskID, _, let endDate, _) = state,
              let startedAt = activeSegmentStartDate
        else {
            activeSegmentStartDate = nil
            return
        }
        activeSegmentStartDate = nil
        let targetEnd = clampedEnd ?? min(nowProvider(), endDate)
        if targetEnd > startedAt {
            onActiveSegmentFinished?(taskID, startedAt, targetEnd)
        }
    }

    private func startTickingIfNeeded() {
        stopTicking()
        guard autoScheduleTicks else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func stopTicking() {
        tickTimer?.invalidate()
        tickTimer = nil
    }
}
