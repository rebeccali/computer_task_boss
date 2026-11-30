import Foundation
import XCTest
@testable import TaskBossCore

private final class TestClock: @unchecked Sendable {
    var now: Date = Date(timeIntervalSince1970: 1_700_000_000)
}

final class WakeEventMonitorTests: XCTestCase {
    @MainActor
    func testRespectsConfigurableTriggerFlags() {
        let suiteName = "taskboss.wake.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        settings.triggerOnScreenWake = false
        settings.triggerOnSystemWake = true
        settings.triggerOnUnlock = false
        settings.triggerOnAppLaunch = true
        settings.wakeCooldownSeconds = 0

        let monitor = WakeEventMonitor(settings: settings)
        var fired: [WakeTriggerKind] = []
        monitor.onTrigger = { fired.append($0) }

        XCTAssertFalse(monitor.handleEvent(.screenWake))
        XCTAssertTrue(monitor.handleEvent(.systemWake))
        XCTAssertFalse(monitor.handleEvent(.screenUnlock))
        XCTAssertTrue(monitor.handleEvent(.appLaunch))

        XCTAssertEqual(fired, [.systemWake, .appLaunch])
    }

    @MainActor
    func testCooldownDebouncesRapidMultiNotificationWakeStorm() {
        let suiteName = "taskboss.cooldown.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        settings.wakeCooldownSeconds = 10

        let clock = TestClock()
        let monitor = WakeEventMonitor(settings: settings, nowProvider: { clock.now })
        var count = 0
        monitor.onTrigger = { _ in count += 1 }

        // Laptop lid open often fires systemWake + screenWake + screenUnlock within 1-2s
        XCTAssertTrue(monitor.handleEvent(.systemWake))
        clock.now = clock.now.addingTimeInterval(1.0)
        XCTAssertFalse(monitor.handleEvent(.screenWake))
        clock.now = clock.now.addingTimeInterval(2.0)
        XCTAssertFalse(monitor.handleEvent(.screenUnlock))
        XCTAssertEqual(count, 1)

        // After cooldown elapses, next wake fires normally
        clock.now = clock.now.addingTimeInterval(12.0)
        XCTAssertTrue(monitor.handleEvent(.screenWake))
        XCTAssertEqual(count, 2)
    }
}
