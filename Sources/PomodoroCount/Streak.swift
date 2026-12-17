import Foundation

/// The streak rule, shared by the header's flame (any pomodoro) and a
/// project row's (that project's pomodoros): one definition of "days in a
/// row", so the two can never disagree about what a run is.
enum Streak {

    /// Consecutive days with at least one pomodoro, ending today — or ending
    /// yesterday, because a streak must not read as broken at midnight before
    /// today's first pomodoro has had a chance to happen.
    ///
    /// `days` holds the *start* of every day that has one, as this calendar
    /// reports it (`startOfDay`, or `DayStarts` below).
    static func length(days: Set<Date>, today: Date, calendar cal: Calendar) -> Int {
        guard !days.isEmpty else { return 0 }

        var cursor = cal.startOfDay(for: today)
        if !days.contains(cursor) {
            let yesterday = dayBefore(cursor, in: cal)
            guard days.contains(yesterday) else { return 0 }
            cursor = yesterday
        }

        var count = 0
        while days.contains(cursor) {
            count += 1
            cursor = dayBefore(cursor, in: cal)
        }
        return count
    }

    /// The start of the day before the one starting at `start`.
    ///
    /// Asked of the calendar, never worked out by subtracting a day. A day
    /// is not 24 hours: where DST skips midnight a day starts at 01:00
    /// (America/Santiago, Sunday 6 Sep 2026), and one day back from there is
    /// Saturday 01:00 — the start of nothing, so every run that crossed that
    /// Sunday read as ending on it (measured: three failing expectations
    /// before this). The second before a day starts is in the day before it,
    /// whatever either day's length.
    static func dayBefore(_ start: Date, in cal: Calendar) -> Date {
        cal.startOfDay(for: start.addingTimeInterval(-1))
    }

    /// A one-day "streak" is just today; there is a run to show, and to
    /// protect, from the second day.
    static func isRun(_ days: Int) -> Bool { days >= 2 }

    /// The start of the day a date falls in, asking the calendar once per
    /// day instead of once per record.
    ///
    /// Records sit very nearly in the order they happened, so one after
    /// another is almost always the same day as the last; the day just
    /// answered is kept and reused while dates keep landing in it. Order
    /// only changes how often the calendar is asked, never the answer.
    struct DayStarts {
        let calendar: Calendar
        private var start = Date.distantPast
        private var end = Date.distantPast

        init(calendar: Calendar) { self.calendar = calendar }

        mutating func start(of date: Date) -> Date {
            if start <= date, date < end { return start }
            // `startOfDay` for the answer, so it is the same value `length`
            // walks with; the interval only says how long that answer holds.
            start = calendar.startOfDay(for: date)
            end = calendar.dateInterval(of: .day, for: date)?.end ?? start
            return start
        }
    }
}
