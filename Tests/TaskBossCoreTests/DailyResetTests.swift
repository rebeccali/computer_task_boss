import Foundation
import XCTest
@testable import TaskBossCore

final class DailyResetTests: XCTestCase {
    private func makeCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return cal
    }

    private func date(_ cal: Calendar, _ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testBoundariesAroundFourAM() {
        let cal = makeCalendar()
        let schedule = DailyResetSchedule(hour: 4, calendar: cal)

        // 2 AM belongs to the previous day's window.
        let lateNight = date(cal, 2026, 12, 2, 2)
        XCTAssertEqual(schedule.mostRecentBoundary(atOrBefore: lateNight), date(cal, 2026, 12, 1, 4))
        XCTAssertEqual(schedule.nextBoundary(after: lateNight), date(cal, 2026, 12, 2, 4))

        let morning = date(cal, 2026, 12, 2, 9)
        XCTAssertEqual(schedule.mostRecentBoundary(atOrBefore: morning), date(cal, 2026, 12, 2, 4))
        XCTAssertEqual(schedule.nextBoundary(after: morning), date(cal, 2026, 12, 3, 4))

        let exactly = date(cal, 2026, 12, 2, 4)
        XCTAssertEqual(schedule.mostRecentBoundary(atOrBefore: exactly), exactly)
        XCTAssertEqual(schedule.nextBoundary(after: exactly), date(cal, 2026, 12, 3, 4))
    }

    func testIsResetDue() {
        let cal = makeCalendar()
        let schedule = DailyResetSchedule(hour: 4, calendar: cal)

        // First run never clears.
        XCTAssertFalse(schedule.isResetDue(lastReset: nil, now: date(cal, 2026, 12, 2, 9)))

        // Cleared last night at 10 PM; still 1 AM, so no boundary has passed yet.
        let lastNight = date(cal, 2026, 12, 1, 22)
        XCTAssertFalse(schedule.isResetDue(lastReset: lastNight, now: date(cal, 2026, 12, 2, 1)))

        // After 4 AM the clear is due.
        XCTAssertTrue(schedule.isResetDue(lastReset: lastNight, now: date(cal, 2026, 12, 2, 4, 1)))

        // Cleared this morning after 4 AM: not due again until tomorrow.
        let thisMorning = date(cal, 2026, 12, 2, 4, 1)
        XCTAssertFalse(schedule.isResetDue(lastReset: thisMorning, now: date(cal, 2026, 12, 2, 23)))
        XCTAssertTrue(schedule.isResetDue(lastReset: thisMorning, now: date(cal, 2026, 12, 3, 8)))

        // Mac asleep for several days: one clear on wake.
        XCTAssertTrue(schedule.isResetDue(lastReset: lastNight, now: date(cal, 2026, 12, 5, 15)))
    }
}
