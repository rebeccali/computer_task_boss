import AppKit
import Foundation

public enum WakeTriggerKind: String, CaseIterable, Sendable {
    case screenWake
    case systemWake
    case screenUnlock
    case appLaunch

    public var displayName: String {
        switch self {
        case .screenWake: return "Screen Wake"
        case .systemWake: return "Laptop Open / System Wake"
        case .screenUnlock: return "Screen Unlock / Login"
        case .appLaunch: return "App Launch"
        }
    }
}

/// Observes macOS wake, display wake, and screen unlock notifications with configurable filters and cooldown debouncing.
@MainActor
public final class WakeEventMonitor {
    private let settings: AppSettings
    private let nowProvider: @Sendable () -> Date
    private var lastTriggerDate: Date?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObserver: NSObjectProtocol?

    public var onTrigger: ((WakeTriggerKind) -> Void)?

    public init(
        settings: AppSettings,
        nowProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.settings = settings
        self.nowProvider = nowProvider
    }

    deinit {
        // Observers are removed via stop() during teardown; token cleanup on main actor.
    }

    public func start() {
        stop()

        let wsCenter = NSWorkspace.shared.notificationCenter

        let screenWakeObserver = wsCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleEvent(.screenWake)
            }
        }

        let systemWakeObserver = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleEvent(.systemWake)
            }
        }

        workspaceObservers = [screenWakeObserver, systemWakeObserver]

        distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleEvent(.screenUnlock)
            }
        }
    }

    public func stop() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()

        if let distributedObserver {
            DistributedNotificationCenter.default().removeObserver(distributedObserver)
            self.distributedObserver = nil
        }
    }

    /// Evaluates whether a trigger event should fire based on settings and cooldown debounce.
    /// Returns true if the trigger fired.
    @discardableResult
    public func handleEvent(_ kind: WakeTriggerKind) -> Bool {
        guard isEnabled(kind) else { return false }

        let now = nowProvider()
        if let last = lastTriggerDate, now.timeIntervalSince(last) < settings.wakeCooldownSeconds {
            return false
        }

        lastTriggerDate = now
        onTrigger?(kind)
        return true
    }

    public func resetCooldown() {
        lastTriggerDate = nil
    }

    private func isEnabled(_ kind: WakeTriggerKind) -> Bool {
        switch kind {
        case .screenWake: return settings.triggerOnScreenWake
        case .systemWake: return settings.triggerOnSystemWake
        case .screenUnlock: return settings.triggerOnUnlock
        case .appLaunch: return settings.triggerOnAppLaunch
        }
    }
}
