import Foundation

/// Decides when the daily task clear is due. The day rolls over at `hour` local time (4 AM by default),
/// so late-night work still counts as the previous day.
public struct DailyResetSchedule: Sendable {
    public let hour: Int
    public let calendar: Calendar

    public init(hour: Int = 4, calendar: Calendar = .current) {
        self.hour = max(0, min(23, hour))
        self.calendar = calendar
    }

    /// The most recent reset boundary at or before `date`.
    public func mostRecentBoundary(atOrBefore date: Date) -> Date {
        let todayBoundary = boundary(onDayOf: date)
        if todayBoundary <= date {
            return todayBoundary
        }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: date) ?? date.addingTimeInterval(-86_400)
        return boundary(onDayOf: yesterday)
    }

    /// The first reset boundary strictly after `date`.
    public func nextBoundary(after date: Date) -> Date {
        let todayBoundary = boundary(onDayOf: date)
        if todayBoundary > date {
            return todayBoundary
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86_400)
        return boundary(onDayOf: tomorrow)
    }

    /// True when a boundary has passed since `lastReset`. A `nil` `lastReset` (first run) is never due,
    /// so installing or updating the app never wipes tasks on the spot.
    public func isResetDue(lastReset: Date?, now: Date) -> Bool {
        guard let lastReset else { return false }
        return lastReset < mostRecentBoundary(atOrBefore: now)
    }

    /// True when the first prompt of the current day hasn't happened yet. Unlike `isResetDue`,
    /// a `nil` (never shown) counts as due, so the morning prompt appears the first time too.
    public func isFirstPromptOfDay(lastShown: Date?, now: Date) -> Bool {
        guard let lastShown else { return true }
        return lastShown < mostRecentBoundary(atOrBefore: now)
    }

    /// The calendar day a moment belongs to, with the day starting at `hour` (2 AM Tuesday → Monday).
    public func logicalDay(of date: Date) -> Date {
        calendar.startOfDay(for: mostRecentBoundary(atOrBefore: date))
    }

    private func boundary(onDayOf date: Date) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: date)
            ?? calendar.startOfDay(for: date).addingTimeInterval(TimeInterval(hour * 3600))
    }
}
