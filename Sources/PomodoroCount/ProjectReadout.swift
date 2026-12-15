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

    /// "of 80 h", beside the progress bar. Plain interpolation into a
    /// `String`, on purpose: as a `LocalizedStringKey` the number picked up
    /// the locale's grouping and printed "of 9,999 h" ("9.999 h" in German)
    /// beside a `progress` line reading "9999". Hours are written one way in
    /// every locale — the same fixed-decimal policy `HoursFormat.number`
    /// spells out.
    static func estimate(hours: Int) -> String {
        "of \(hours) h"
    }

    /// "38 pomodoros · 14 days".
    static func counts(_ stats: ProjectStats) -> String {
        "\(stats.pomodoros) \(stats.pomodoros == 1 ? "pomodoro" : "pomodoros")"
            + " · \(stats.daysWorked) \(stats.daysWorked == 1 ? "day" : "days")"
    }

    /// "1.7 h today · 6.5 h last 7 days" — so the lifetime number has a
    /// recent one beside it. "last 7 days", not "this week": the figure is
    /// rolling, and the trend bars on the same card are calendar weeks, so
    /// "7 h this week" beside a last bar of "4 h" read as a contradiction.
    static func recent(_ stats: ProjectStats) -> String {
        "\(HoursFormat.text(minutes: stats.minutesToday)) today"
            + " · \(HoursFormat.text(minutes: stats.minutesThisWeek)) last 7 days"
    }

    /// The lines under a collapsed card's name: counts and recent work, or
    /// "Not started" alone for a project with no records — two lines of
    /// "0 min" and "0 pomodoros · 0 days" said the same thing more noisily.
    static func summaryLines(_ stats: ProjectStats) -> [String] {
        guard stats.pomodoros > 0 else { return [span(stats, finishedOn: nil)] }
        return [counts(stats), recent(stats)]
    }

    /// "Started Nov 3" for a live project, "Nov 3 – Dec 12" for a finished
    /// one, "Not started" before the first pomodoro.
    ///
    /// A finished span that began and ended on one day is that one date —
    /// "Dec 12 – Dec 12" says the same thing twice. When either end needs its
    /// year, both carry one: "Nov 3, 2026 – Jan 4" reads as if Jan 4 were in
    /// 2026 too.
    static func span(_ stats: ProjectStats, finishedOn: Date?,
                     relativeTo now: Date = Date(), calendar: Calendar = .current) -> String {
        span(stats, finishedOn: finishedOn, separator: " – ", relativeTo: now, calendar: calendar)
    }

    /// `span` with the two ends joined by `separator` — a dash for the eye,
    /// "to" for VoiceOver, which reads a dash as a symbol or not at all.
    ///
    /// A finished span ends at the later of the finish and the last worked
    /// day. A record dated after the finish (a clock that was wrong, a hand
    /// edit) still counts in the total beside it, and ending at the finish
    /// alone read "Oct 10 – Jun 1" for a span the total had run past.
    private static func span(_ stats: ProjectStats, finishedOn: Date?, separator: String,
                             relativeTo now: Date, calendar: Calendar) -> String {
        guard let first = stats.firstDay else { return "Not started" }
        guard let finishedOn else {
            return "Started \(day(first, relativeTo: now, calendar: calendar))"
        }
        let end = max(finishedOn, stats.lastDay ?? finishedOn)
        if calendar.isDate(first, inSameDayAs: end) {
            return day(end, relativeTo: now, calendar: calendar)
        }
        let withYear = !isInYear(of: now, first, calendar)
            || !isInYear(of: now, end, calendar)
        return "\(day(first, withYear: withYear, calendar: calendar))"
            + separator + day(end, withYear: withYear, calendar: calendar)
    }

    /// "5.2 h a week"; nil before any record.
    ///
    /// "under 1 min a week" when there is recent work but too little to
    /// round to a minute: the outlook is decided on the true pace, so it can
    /// name a date there, and "0 min a week" beside a date read as a
    /// projection from nothing.
    static func pace(_ stats: ProjectStats) -> String? {
        guard let pace = stats.paceMinutesPerWeek else { return nil }
        if pace == 0 && stats.hasRecentWork { return "under 1 min a week" }
        return "\(HoursFormat.text(minutes: pace)) a week"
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

    /// A finished row's estimate line: "5.8 h of 5 h estimated"; nil with
    /// no estimate. The finished row has no bar to set it against, so the
    /// word says which number was the guess.
    static func estimateComparison(_ stats: ProjectStats, estimateHours: Int?) -> String? {
        estimateHours.map { "\(progress(stats, estimateHours: $0)) estimated" }
    }

    /// What VoiceOver reads for a finished row: the card's sentence, said to
    /// be over — the row looks like a live card's summary otherwise.
    static func finishedAccessibilityValue(_ stats: ProjectStats, estimateHours: Int?) -> String {
        "Finished. " + accessibilityValue(stats, estimateHours: estimateHours)
    }

    /// The same, ending on the dates the row's line shows — "…, 14 days
    /// worked, Nov 3 to Dec 12" — so VoiceOver hears what the eye reads.
    /// Lower-cased "not started" for a project with no records, because here
    /// it ends a sentence rather than standing alone.
    static func finishedAccessibilityValue(_ stats: ProjectStats, estimateHours: Int?,
                                           finishedOn: Date, relativeTo now: Date = Date(),
                                           calendar: Calendar = .current) -> String {
        let dates = stats.firstDay == nil
            ? "not started"
            : span(stats, finishedOn: finishedOn, separator: " to ",
                   relativeTo: now, calendar: calendar)
        return finishedAccessibilityValue(stats, estimateHours: estimateHours) + ", " + dates
    }

    /// What VoiceOver reads for a card, as one sentence.
    /// "31.5 hours of 80 hours, …" — the estimate spoken with its unit, so
    /// the sentence does not end on a bare number and one reads "of 1 hour".
    static func accessibilityValue(_ stats: ProjectStats, estimateHours: Int?) -> String {
        HoursFormat.spoken(minutes: stats.minutes)
            + (estimateHours.map { " of \(HoursFormat.spoken(minutes: $0 * 60))" } ?? "")
            + ", \(stats.pomodoros) \(stats.pomodoros == 1 ? "pomodoro" : "pomodoros")"
            + ", \(stats.daysWorked) \(stats.daysWorked == 1 ? "day" : "days") worked"
    }

    /// The trend as one value. The bars carry nothing a screen reader can
    /// get at, so this states it instead of exposing 26 unlabelled shapes —
    /// the same call `Sparkline.spokenValue` makes.
    static func trendSummary(_ weeks: [WeekStat]) -> String {
        guard let latest = weeks.last else { return "No work yet" }
        return "\(weeks.count) \(weeks.count == 1 ? "week" : "weeks"), "
            + "\(HoursFormat.spoken(minutes: latest.minutes)) in the latest week"
    }

    /// "Nov 3", or "Nov 3, 2025" for a date outside `now`'s year: a card for
    /// a project finished two years ago must not read as last spring's.
    static func day(_ date: Date, relativeTo now: Date, calendar: Calendar) -> String {
        day(date, withYear: !isInYear(of: now, date, calendar), calendar: calendar)
    }

    /// From a template, not a fixed format, so the order and abbreviations
    /// are the locale's: "Dec 29" in English, "29. Dez." in German, where a
    /// fixed "MMM d" gave "Dez. 29".
    private static func day(_ date: Date, withYear: Bool, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        formatter.setLocalizedDateFormatFromTemplate(withYear ? "yMMMd" : "MMMd")
        return formatter.string(from: date)
    }

    private static func isInYear(of now: Date, _ date: Date, _ calendar: Calendar) -> Bool {
        calendar.component(.year, from: date) == calendar.component(.year, from: now)
    }
}
