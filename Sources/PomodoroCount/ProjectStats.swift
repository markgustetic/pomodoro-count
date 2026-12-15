import Foundation

/// One calendar week of a project's life.
struct WeekStat: Equatable, Identifiable {
    /// The start of the week, in the calendar the stats were computed with.
    let start: Date
    let minutes: Int
    var id: Date { start }
}

/// What the estimate and the recent pace say about the rest of the job.
enum Outlook: Equatable {
    /// No estimate, so nothing to project against.
    case noEstimate
    /// Work left, and a pace to divide it by.
    case projected(Date)
    /// Work left, a pace, and a finish more than `ProjectStats.farOffYears`
    /// away — too far for a date to mean anything.
    case farOff
    /// An estimate, work left, and none of it recent.
    case stalled
    /// At or past the estimate. Zero means exactly met.
    case reached(overMinutes: Int)
}

/// Everything a project's card says, as numbers.
///
/// Pure, free of SwiftUI and of `AppModel`, for the reason `HeatmapLayout`
/// and `CategoryAdvance` are: a rendered card isn't assertable, the
/// arithmetic behind it is — and this arithmetic has edges (a two-day-old
/// project, a year-long one, one that finished months ago) that nobody would
/// hit by clicking around.
struct ProjectStats: Equatable {
    var pomodoros = 0
    var minutes = 0
    /// Distinct calendar days with at least one record.
    var daysWorked = 0
    /// Start of the day of the first record; nil before any. This *is* the
    /// project's start — there is no stored one to disagree with it.
    var firstDay: Date?
    var lastDay: Date?
    var minutesToday = 0
    /// Today and the six days before — the week `AppModel.weekCount` uses,
    /// so a card and the "This week" tile cannot mean two different weeks.
    /// Worded "last 7 days" on the card (`ProjectReadout.recent`): the trend
    /// bars beside it are calendar weeks, and "this week" next to a bar for
    /// the calendar week read as two answers to one question.
    var minutesThisWeek = 0
    /// Oldest first, idle weeks included at zero so a stall is a visible gap.
    var weeks: [WeekStat] = []
    /// True when the project's life is longer than `maxWeeks` and `weeks`
    /// holds only the tail. The totals above are never truncated.
    var weeksTruncated = false
    /// Minutes per week over the recent window; nil before any record.
    var paceMinutesPerWeek: Int?
    /// True when the pace window holds any minutes at all. The pace above is
    /// rounded for showing, so under about two minutes a week it reads 0
    /// while the outlook — decided on the true figure — still projects a
    /// date. This is what lets the card say "under 1 min a week" there
    /// instead of a date projected from "0 min a week".
    var hasRecentWork = false
    var outlook: Outlook = .noEstimate

    /// Half a year of weekly bars. Past that, 26 bars in a ~250pt card are
    /// already under 8pt each, and older weeks say little about now. Every
    /// trend is drawn on this many slots, however young the project
    /// (`TrendLayout`), so the cards line up.
    static let maxWeeks = 26

    /// How far ahead a projected finish is still worth naming as a date.
    /// Past five years the date is noise — a few slow weeks move it by years —
    /// and a 9999-hour estimate at a minute a week would otherwise name a day
    /// in the year 13524. Comfortably inside `Calendar`'s range either way.
    static let farOffYears = 5

    /// One project to compute for.
    struct Request {
        let name: String
        let estimateHours: Int?
        /// The moment the stats are measured to: now for a live project, the
        /// day it finished for a finished one. Per request, because each
        /// finished project ended on its own day.
        let endingAt: Date
    }

    /// How far along the estimate, 0...1. Past the estimate stays at 1; the
    /// text beside the bar carries the overage.
    func fraction(ofEstimateHours estimate: Int) -> Double {
        min(1, Double(minutes) / Double(max(1, estimate * 60)))
    }

    /// Stats for every project asked for, keyed by normalized name, in one
    /// pass over `records` — the Projects view shows several cards and must
    /// not walk the whole history once per card.
    ///
    /// `fallbackMinutes` prices a record that stored no length: one written
    /// before lengths were kept. It is the current Focus setting, which means
    /// changing that setting re-prices exactly those records and no others.
    static func compute(records: [Record], requests: [Request],
                        fallbackMinutes: Int,
                        calendar: Calendar = .current) -> [String: ProjectStats] {
        let wanted = Set(requests.map { Category.normalized($0.name) })
        // Minutes per calendar day per project. Days, not records, are what
        // everything below is built from.
        var minutesByDay: [String: [Date: Int]] = [:]
        var counts: [String: Int] = [:]
        for record in records {
            guard let key = record.category.map(Category.normalized), wanted.contains(key)
            else { continue }
            let day = calendar.startOfDay(for: record.at)
            minutesByDay[key, default: [:]][day, default: 0] += record.minutes ?? fallbackMinutes
            counts[key, default: 0] += 1
        }

        // Two requests with one normalized name cannot arrive through the
        // app — a finished project's name is reserved — so there is no
        // merging here. Should a hand-edited file produce them, the later
        // request's stats are the ones kept.
        var result: [String: ProjectStats] = [:]
        for request in requests {
            let key = Category.normalized(request.name)
            result[key] = stats(days: minutesByDay[key] ?? [:],
                                pomodoros: counts[key] ?? 0,
                                estimateHours: request.estimateHours,
                                endingAt: request.endingAt,
                                calendar: calendar)
        }
        return result
    }

    private static func stats(days: [Date: Int], pomodoros: Int, estimateHours: Int?,
                              endingAt: Date, calendar: Calendar) -> ProjectStats {
        var s = ProjectStats()
        s.pomodoros = pomodoros
        guard let first = days.keys.min(), let last = days.keys.max() else {
            // Nothing logged. With an estimate that is honestly "work left,
            // none of it recent"; `ProjectReadout` chooses not to say so for
            // a project that has not started.
            if estimateHours != nil { s.outlook = .stalled }
            return s
        }

        let today = calendar.startOfDay(for: endingAt)
        s.minutes = days.values.reduce(0, +)
        s.daysWorked = days.count
        s.firstDay = first
        s.lastDay = last
        s.minutesToday = days[today] ?? 0
        s.minutesThisWeek = minutes(in: days, last: 7, endingOn: today, calendar: calendar)

        // Weeks, from the first record's week through the week of the end —
        // not of the last record. A record dated after the end (a hand-edited
        // file, a clock that was wrong for a day) still counts in the totals
        // above, but one bogus future date must not drag the 26-week window
        // off into weeks that haven't happened and hide every real one.
        var byWeek: [Date: Int] = [:]
        for (day, minutes) in days {
            byWeek[weekStart(of: day, calendar), default: 0] += minutes
        }
        var all: [WeekStat] = []
        var cursor = weekStart(of: first, calendar)
        let finalWeek = weekStart(of: today, calendar)
        while cursor <= finalWeek {
            all.append(WeekStat(start: cursor, minutes: byWeek[cursor] ?? 0))
            // Step by asking the calendar where the next week starts, through
            // the same `weekStart` the keys came from, never by adding a week.
            // Where a DST change skips midnight on the day a week begins
            // (America/Santiago, Sun 6 Sep 2026, Sunday-first) that week
            // starts at 01:00, and adding a week from there stayed at 01:00
            // while every later key was 00:00 — so every later bar read zero.
            // A start that does not move forward ends the loop, so no
            // calendar can make it spin.
            guard let end = calendar.dateInterval(of: .weekOfYear, for: cursor)?.end
            else { break }
            let next = weekStart(of: end, calendar)
            guard next > cursor else { break }
            cursor = next
        }
        s.weeksTruncated = all.count > maxWeeks
        s.weeks = Array(all.suffix(maxWeeks))

        // Pace over a trailing window: the project's age in days, held to
        // 7...28. Four weeks is recent enough to project from and long enough
        // to smooth one bad week. A project younger than that is averaged
        // over its own life — and never over less than a week, or two good
        // days on a new project would project a year of them.
        let age = (calendar.dateComponents([.day], from: first, to: today).day ?? 0) + 1
        let window = min(28, max(7, age))
        let recent = minutes(in: days, last: window, endingOn: today, calendar: calendar)
        // The whole minutes are for showing; the projection divides by the
        // true figure. Dividing by the rounded one turned 0.6 a week into 1
        // and named a finish years too early.
        let pace = Double(recent) * 7 / Double(window)
        s.paceMinutesPerWeek = Int(pace.rounded())
        s.hasRecentWork = recent > 0

        if let estimateHours {
            let target = estimateHours * 60
            if s.minutes >= target {
                s.outlook = .reached(overMinutes: s.minutes - target)
            } else if pace <= 0 {
                s.outlook = .stalled
            } else {
                // Rounded up to a whole day: "around the 14th" should not
                // name a day the work could not be done by. Compared as a
                // Double before it becomes an Int, so a tiny pace against a
                // huge estimate cannot overflow on its way to `.farOff`.
                let daysLeft = (Double(target - s.minutes) / pace * 7).rounded(.up)
                let limit = calendar.date(byAdding: .year, value: farOffYears, to: today)
                    .flatMap { calendar.dateComponents([.day], from: today, to: $0).day }
                if let limit, daysLeft > Double(limit) {
                    s.outlook = .farOff
                } else {
                    s.outlook = calendar.date(byAdding: .day, value: Int(daysLeft), to: today)
                        .map(Outlook.projected) ?? .stalled
                }
            }
        }
        return s
    }

    /// Minutes across the `count` days ending on `day`, inclusive.
    private static func minutes(in days: [Date: Int], last count: Int, endingOn day: Date,
                                calendar: Calendar) -> Int {
        // Snapped to the start of its day. `day` is a start of day, but on a
        // day whose midnight DST skipped that start is 01:00, and counting
        // back from 01:00 lands on 01:00 — after the 00:00 key of the
        // window's first day, which then fell out of "last 7 days", the pace
        // and the outlook (America/Santiago, Sun 6 Sep 2026, measured).
        let start = calendar.date(byAdding: .day, value: -(count - 1), to: day)
            .map(calendar.startOfDay(for:)) ?? day
        return days.reduce(0) { $0 + ($1.key >= start && $1.key <= day ? $1.value : 0) }
    }

    private static func weekStart(of date: Date, _ calendar: Calendar) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }
}
