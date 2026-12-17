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

    /// Consecutive weeks with a pomodoro on at least `perWeek` different
    /// days, ending this week — or last week, for `length`'s reason one
    /// size up: a week still in progress has not been missed yet. It counts
    /// from the moment its target is met and is passed over until then.
    ///
    /// A week is the calendar's (`.weekOfYear`, so its first weekday), the
    /// same weeks a project's trend is drawn in. Walked backwards from
    /// today and stopped at the first week that fell short, so the cost is
    /// the length of the run, not the age of the store.
    static func weeks(days: Set<Date>, perWeek: Int, today: Date, calendar cal: Calendar) -> Int {
        guard perWeek >= 1, !days.isEmpty,
              var week = cal.dateInterval(of: .weekOfYear, for: today) else { return 0 }

        var count = 0
        var inProgress = true
        while true {
            if daysWorked(in: week, days: days, calendar: cal) >= perWeek {
                count += 1
            } else if !inProgress {
                break
            }
            inProgress = false
            // The week holding the second before this one starts, for the
            // reason `dayBefore` gives: never a week subtracted from a start.
            guard let previous = cal.dateInterval(of: .weekOfYear,
                                                  for: week.start.addingTimeInterval(-1))
            else { break }
            week = previous
        }
        return count
    }

    /// How many of `days` fall in `week`, found by stepping through the
    /// week's own days rather than testing every day ever worked.
    private static func daysWorked(in week: DateInterval, days: Set<Date>,
                                   calendar cal: Calendar) -> Int {
        var worked = 0
        var cursor = cal.startOfDay(for: week.end.addingTimeInterval(-1))
        while cursor >= week.start {
            if days.contains(cursor) { worked += 1 }
            cursor = dayBefore(cursor, in: cal)
        }
        return worked
    }

    /// A one-day "streak" is just today; there is a run to show, and to
    /// protect, from the second day — or the second week, for a project
    /// that counts in weeks.
    static func isRun(_ count: Int) -> Bool { count >= 2 }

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
