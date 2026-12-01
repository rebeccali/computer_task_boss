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
        let trimmed = taskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle: String
        if trimmed.count > maxTaskCharacters {
            displayTitle = String(trimmed.prefix(maxTaskCharacters - 1)) + "…"
        } else {
            displayTitle = trimmed
        }
        let timeStr = format(seconds: remainingSeconds)
        return isPaused ? "\(displayTitle)  ⏸ \(timeStr)" : "\(displayTitle)  \(timeStr)"
    }
}

/// Wall-clock-accurate countdown timer engine with pause, resume, extend, and snooze support.
@MainActor
public final class TimerEngine: ObservableObject {
    @Published public private(set) var state: TimerState = .idle
    @Published public private(set) var remainingSeconds: TimeInterval = 0
    @Published public private(set) var progress: Double = 0

    public var onExpired: ((_ taskID: String, _ taskTitle: String) -> Void)?

    private let nowProvider: @Sendable () -> Date
    private var tickTimer: Timer?
    private let autoScheduleTicks: Bool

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

    public func start(task: TaskItem, durationMinutes: Int) {
        start(taskID: task.id, taskTitle: task.title, durationSeconds: TimeInterval(max(1, durationMinutes) * 60))
    }

    public func start(taskID: String, taskTitle: String, durationSeconds: TimeInterval) {
        let clamped = max(1, durationSeconds)
        let endDate = nowProvider().addingTimeInterval(clamped)
        state = .running(taskID: taskID, taskTitle: taskTitle, endDate: endDate, totalDuration: clamped)
        remainingSeconds = clamped
        progress = 0
        startTickingIfNeeded()
    }

    public func pause() {
        guard case .running(let taskID, let taskTitle, let endDate, let total) = state else { return }
        stopTicking()
        let remaining = max(0, endDate.timeIntervalSince(nowProvider()))
        state = .paused(taskID: taskID, taskTitle: taskTitle, remaining: remaining, totalDuration: total)
        remainingSeconds = remaining
        progress = total > 0 ? min(1, max(0, 1 - (remaining / total))) : 1
    }

    public func resume() {
        guard case .paused(let taskID, let taskTitle, let remaining, let total) = state else { return }
        let clamped = max(1, remaining)
        let endDate = nowProvider().addingTimeInterval(clamped)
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

    /// Starts a fresh snooze countdown of `minutes` (e.g., 10 or 30 minutes) for the current/expired task.
    public func snooze(minutes: Int) {
        guard let taskID = state.activeTaskID, let taskTitle = state.activeTaskTitle else { return }
        let seconds = TimeInterval(max(1, minutes) * 60)
        start(taskID: taskID, taskTitle: taskTitle, durationSeconds: seconds)
    }

    public func stop() {
        stopTicking()
        state = .idle
        remainingSeconds = 0
        progress = 0
    }

    /// Evaluates current wall clock against `endDate`. Safe to call directly in tests or on wake.
    public func tick() {
        guard case .running(let taskID, let taskTitle, let endDate, let total) = state else { return }
        let remaining = endDate.timeIntervalSince(nowProvider())
        if remaining <= 0 {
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
