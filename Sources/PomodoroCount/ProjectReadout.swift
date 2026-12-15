import Foundation

/// Every string a project card shows, built from `ProjectStats`.
///
/// Extracted and pure for the reason `HistoryReadout.tooltip` and
/// `AppModel.completionBody` are: wording is behaviour, singulars and empty
/// cases are where it goes wrong, and none of it can be asserted once it is
/// inside a `Text`.
///
/// `relativeTo` and `calendar` default to now and the user's calendar; tests
/// pass fixed ones.
enum ProjectReadout {

    /// "31.5 h of 80 h", or "31.5 h" with nothing to measure against.
    static func progress(_ stats: ProjectStats, estimateHours: Int?) -> String {
        let total = HoursFormat.text(minutes: stats.minutes)
        guard let estimateHours else { return total }
        return "\(total) of \(estimateHours) h"
    }

    /// "38 pomodoros · 14 days".
    static func counts(_ stats: ProjectStats) -> String {
        "\(stats.pomodoros) \(stats.pomodoros == 1 ? "pomodoro" : "pomodoros")"
            + " · \(stats.daysWorked) \(stats.daysWorked == 1 ? "day" : "days")"
    }

    /// "1.7 h today · 6.5 h this week" — so the lifetime number has a recent
    /// one beside it.
    static func recent(_ stats: ProjectStats) -> String {
        "\(HoursFormat.text(minutes: stats.minutesToday)) today"
            + " · \(HoursFormat.text(minutes: stats.minutesThisWeek)) this week"
    }

    /// "Started Nov 3" for a live project, "Nov 3 – Dec 12" for a finished
    /// one, "Not started" before the first pomodoro.
    static func span(_ stats: ProjectStats, finishedOn: Date?,
                     relativeTo now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let first = stats.firstDay else { return "Not started" }
        let start = day(first, relativeTo: now, calendar: calendar)
        guard let finishedOn else { return "Started \(start)" }
        return "\(start) – \(day(finishedOn, relativeTo: now, calendar: calendar))"
    }

    /// "5.2 h a week"; nil before any record.
    static func pace(_ stats: ProjectStats) -> String? {
        stats.paceMinutesPerWeek.map { "\(HoursFormat.text(minutes: $0)) a week" }
    }

    /// The projection line; nil when there is nothing worth saying — no
    /// estimate, or a project nobody has started ("No recent work" on a
    /// project with no work at all is noise).
    ///
    /// "around", because the date is only as good as the estimate and the
    /// last four weeks, and the word says so in the one place it matters.
    static func outlook(_ stats: ProjectStats, relativeTo now: Date = Date(),
                        calendar: Calendar = .current) -> String? {
        guard stats.firstDay != nil else { return nil }
        switch stats.outlook {
        case .noEstimate:
            return nil
        case .projected(let date):
            return "At this pace: around \(day(date, relativeTo: now, calendar: calendar))"
        case .farOff:
            return "At this pace: more than \(ProjectStats.farOffYears) years away"
        case .stalled:
            return "No recent work"
        case .reached(let over):
            return over == 0 ? "Estimate reached" : "\(HoursFormat.text(minutes: over)) over"
        }
    }

    /// The trend's hover card: "Week of Nov 2 · 6.5 h".
    static func weekTooltip(_ week: WeekStat, relativeTo now: Date = Date(),
                            calendar: Calendar = .current) -> String {
        "Week of \(day(week.start, relativeTo: now, calendar: calendar))"
            + " · \(HoursFormat.text(minutes: week.minutes))"
    }

    /// A finished project's one line: "31.5 h · Nov 3 – Dec 12".
    static func finishedLine(_ stats: ProjectStats, finishedOn: Date,
                             relativeTo now: Date = Date(),
                             calendar: Calendar = .current) -> String {
        "\(HoursFormat.text(minutes: stats.minutes))"
            + " · \(span(stats, finishedOn: finishedOn, relativeTo: now, calendar: calendar))"
    }

    /// What VoiceOver reads for a card, as one sentence.
    static func accessibilityValue(_ stats: ProjectStats, estimateHours: Int?) -> String {
        HoursFormat.spoken(minutes: stats.minutes)
            + (estimateHours.map { " of \($0)" } ?? "")
            + ", \(stats.pomodoros) \(stats.pomodoros == 1 ? "pomodoro" : "pomodoros")"
            + ", \(stats.daysWorked) \(stats.daysWorked == 1 ? "day" : "days") worked"
    }

    /// The trend as one value. The bars carry nothing a screen reader can
    /// get at, so this states it instead of exposing 26 unlabelled shapes —
    /// the same call `Sparkline.spokenValue` makes.
    static func trendSummary(_ weeks: [WeekStat]) -> String {
        guard let latest = weeks.last else { return "No work yet" }
        return "\(weeks.count) \(weeks.count == 1 ? "week" : "weeks"), "
            + "\(HoursFormat.spoken(minutes: latest.minutes)) in the most recent"
    }

    /// "Nov 3", or "Nov 3, 2025" for a date outside `now`'s year: a card for
    /// a project finished two years ago must not read as last spring's.
    static func day(_ date: Date, relativeTo now: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        formatter.dateFormat = sameYear ? "MMM d" : "MMM d, yyyy"
        return formatter.string(from: date)
    }
}
