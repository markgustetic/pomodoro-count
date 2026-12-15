import Testing
import Foundation
@testable import PomodoroCount

@Suite struct ProjectReadoutTests {

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        c.locale = Locale(identifier: "en_US")
        return c
    }

    private func at(_ month: Int, _ day: Int, year: Int = 2026) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private var now: Date { at(12, 15) }

    /// 38 pomodoros, 31.5 hours, 14 days, started 3 November, last worked
    /// 12 December — the day the finished-row tests finish it on, since a
    /// finished span runs to the later of the finish and the last day.
    private var busy: ProjectStats {
        var s = ProjectStats()
        s.pomodoros = 38
        s.minutes = 1890
        s.daysWorked = 14
        s.firstDay = at(11, 3)
        s.lastDay = at(12, 12)
        s.minutesToday = 100
        s.minutesThisWeek = 390
        s.paceMinutesPerWeek = 312
        return s
    }

    @Test func progressWithAndWithoutAnEstimate() {
        #expect(ProjectReadout.progress(busy, estimateHours: 80) == "31.5 h of 80 h")
        #expect(ProjectReadout.progress(busy, estimateHours: nil) == "31.5 h")
    }

    @Test func countsUseSingularsWhereTheyApply() {
        #expect(ProjectReadout.counts(busy) == "38 pomodoros · 14 days")
        var one = ProjectStats()
        one.pomodoros = 1
        one.daysWorked = 1
        #expect(ProjectReadout.counts(one) == "1 pomodoro · 1 day")
    }

    /// "last 7 days", not "this week": the figure is rolling, and the trend
    /// bars beside it are calendar weeks.
    @Test func recentNamesTodayAndTheLastSevenDays() {
        #expect(ProjectReadout.recent(busy) == "1.7 h today · 6.5 h last 7 days")
        #expect(ProjectReadout.recent(ProjectStats()) == "0 min today · 0 min last 7 days")
    }

    @Test func spanOfALiveProjectIsItsStart() {
        #expect(ProjectReadout.span(busy, finishedOn: nil, relativeTo: now, calendar: cal)
                == "Started Nov 3")
    }

    @Test func spanOfAFinishedProjectIsBothEnds() {
        #expect(ProjectReadout.span(busy, finishedOn: at(12, 12), relativeTo: now, calendar: cal)
                == "Nov 3 – Dec 12")
    }

    /// One day is one date, not "Dec 12 – Dec 12".
    @Test func aSpanOfOneDayIsOneDate() {
        var s = busy
        s.firstDay = at(12, 12)
        #expect(ProjectReadout.span(s, finishedOn: at(12, 12).addingTimeInterval(15 * 3600),
                                    relativeTo: now, calendar: cal)
                == "Dec 12")
    }

    /// When either end needs its year both carry one; "Nov 3, 2026 – Jan 4"
    /// reads as if the end were in the year named.
    @Test func aSpanAcrossNewYearCarriesTheYearOnBothEnds() {
        #expect(ProjectReadout.span(busy, finishedOn: at(1, 4, year: 2027),
                                    relativeTo: at(1, 10, year: 2027), calendar: cal)
                == "Nov 3, 2026 – Jan 4, 2027")
        var late = busy
        late.firstDay = at(12, 1)
        #expect(ProjectReadout.span(late, finishedOn: at(1, 4, year: 2027),
                                    relativeTo: now, calendar: cal)
                == "Dec 1, 2026 – Jan 4, 2027")
    }

    /// Dates follow the calendar's locale: day before month in German.
    @Test func datesFollowTheLocale() {
        var de = cal
        de.locale = Locale(identifier: "de_DE")
        #expect(ProjectReadout.day(at(12, 29), relativeTo: now, calendar: de) == "29. Dez.")
        #expect(ProjectReadout.day(at(2, 14, year: 2027), relativeTo: now, calendar: de)
                == "14. Feb. 2027")
    }

    @Test func aProjectWithNoRecordsHasNotStarted() {
        #expect(ProjectReadout.span(ProjectStats(), finishedOn: nil, relativeTo: now, calendar: cal)
                == "Not started")
    }

    /// A date in another year carries it; "Mar 3" alone would be ambiguous
    /// on a card that is two years old.
    @Test func aDateInAnotherYearCarriesTheYear() {
        var old = busy
        old.firstDay = at(3, 3, year: 2025)
        old.lastDay = at(4, 9, year: 2025)
        #expect(ProjectReadout.span(old, finishedOn: at(4, 9, year: 2025),
                                    relativeTo: now, calendar: cal)
                == "Mar 3, 2025 – Apr 9, 2025")
    }

    @Test func paceIsHoursAWeek() {
        #expect(ProjectReadout.pace(busy) == "5.2 h a week")
        #expect(ProjectReadout.pace(ProjectStats()) == nil)
    }

    /// A pace that rounds to nothing beside a projected date read "0 min a
    /// week" — a date projected from zero. There is work; it is just small.
    @Test func aPaceTooSmallToRoundSaysSo() {
        var s = busy
        s.paceMinutesPerWeek = 0
        s.hasRecentWork = true
        #expect(ProjectReadout.pace(s) == "under 1 min a week")
        s.hasRecentWork = false
        #expect(ProjectReadout.pace(s) == "0 min a week")
    }

    /// No grouping separator, in any locale: "of 9999 h", as `progress`
    /// prints it, never "of 9,999 h" or "of 9.999 h".
    @Test func theEstimateIsPrintedWithoutGrouping() {
        #expect(ProjectReadout.estimate(hours: 80) == "of 80 h")
        #expect(ProjectReadout.estimate(hours: 9999) == "of 9999 h")
        #expect(ProjectReadout.progress(busy, estimateHours: 9999).hasSuffix(" of 9999 h"))
    }

    /// Collapsed, a project nobody has started says so, instead of two lines
    /// of zeros.
    @Test func theSummaryOfAnUnstartedProjectIsOneLine() {
        #expect(ProjectReadout.summaryLines(ProjectStats()) == ["Not started"])
        #expect(ProjectReadout.summaryLines(busy)
                == ["38 pomodoros · 14 days", "1.7 h today · 6.5 h last 7 days"])
    }

    @Test func outlookSaysWhatTheEstimateImplies() {
        var s = busy
        s.outlook = .noEstimate
        #expect(ProjectReadout.outlook(s, relativeTo: now, calendar: cal) == nil)
        s.outlook = .projected(at(2, 14, year: 2027))
        #expect(ProjectReadout.outlook(s, relativeTo: now, calendar: cal)
                == "At this pace: around Feb 14, 2027")
        s.outlook = .projected(at(12, 29))
        #expect(ProjectReadout.outlook(s, relativeTo: now, calendar: cal)
                == "At this pace: around Dec 29")
        s.outlook = .farOff
        #expect(ProjectReadout.outlook(s, relativeTo: now, calendar: cal)
                == "At this pace: more than 5 years away")
        s.outlook = .stalled
        #expect(ProjectReadout.outlook(s, relativeTo: now, calendar: cal) == "No recent work")
        s.outlook = .reached(overMinutes: 0)
        #expect(ProjectReadout.outlook(s, relativeTo: now, calendar: cal) == "Estimate reached")
        s.outlook = .reached(overMinutes: 240)
        #expect(ProjectReadout.outlook(s, relativeTo: now, calendar: cal) == "4 h over")
    }

    /// "No recent work" on a project nobody has started is noise.
    @Test func aProjectNotStartedHasNoOutlook() {
        var s = ProjectStats()
        s.outlook = .stalled
        #expect(ProjectReadout.outlook(s, relativeTo: now, calendar: cal) == nil)
    }

    @Test func aWeekNamesItsStartAndItsHours() {
        #expect(ProjectReadout.weekTooltip(WeekStat(start: at(11, 2), minutes: 390),
                                           relativeTo: now, calendar: cal)
                == "Week of Nov 2 · 6.5 h")
    }

    @Test func aFinishedLineIsTheTotalAndTheSpan() {
        #expect(ProjectReadout.finishedLine(busy, finishedOn: at(12, 12),
                                            relativeTo: now, calendar: cal)
                == "31.5 h · Nov 3 – Dec 12")
    }

    /// A finished row compares what it took with what was estimated, and
    /// says nothing without an estimate.
    @Test func aFinishedRowComparesItsTotalWithTheEstimate() {
        #expect(ProjectReadout.estimateComparison(busy, estimateHours: 80)
                == "31.5 h of 80 h estimated")
        #expect(ProjectReadout.estimateComparison(busy, estimateHours: 9999)
                == "31.5 h of 9999 h estimated")
        #expect(ProjectReadout.estimateComparison(busy, estimateHours: nil) == nil)
    }

    @Test func voiceOverHearsAFinishedRowAsFinished() {
        #expect(ProjectReadout.finishedAccessibilityValue(busy, estimateHours: 80)
                == "Finished. 31.5 hours of 80 hours, 38 pomodoros, 14 days worked")
    }

    /// A record dated after the finish (clock skew, a hand edit) counts in
    /// the total, so the span has to reach it, or the line reads backwards.
    @Test func aFinishedSpanEndsAtTheLastWorkedDayWhenThatIsLater() {
        var late = busy
        late.firstDay = at(10, 10)
        late.lastDay = at(12, 14)
        #expect(ProjectReadout.span(late, finishedOn: at(12, 1), relativeTo: now, calendar: cal)
                == "Oct 10 – Dec 14")
        #expect(ProjectReadout.finishedLine(late, finishedOn: at(12, 1),
                                            relativeTo: now, calendar: cal)
                == "31.5 h · Oct 10 – Dec 14")
        // Records all before the finish: the finish is still the end.
        late.lastDay = at(11, 20)
        #expect(ProjectReadout.span(late, finishedOn: at(12, 1), relativeTo: now, calendar: cal)
                == "Oct 10 – Dec 1")
    }

    /// The sighted line carries the dates, so VoiceOver hears them too —
    /// "to" rather than a dash, which a screen reader reads as a symbol.
    @Test func voiceOverHearsAFinishedRowsDates() {
        #expect(ProjectReadout.finishedAccessibilityValue(busy, estimateHours: 80,
                                                          finishedOn: at(12, 12),
                                                          relativeTo: now, calendar: cal)
                == "Finished. 31.5 hours of 80 hours, 38 pomodoros, 14 days worked, Nov 3 to Dec 12")
        var oneDay = busy
        oneDay.firstDay = at(12, 12)
        oneDay.lastDay = at(12, 12)
        #expect(ProjectReadout.finishedAccessibilityValue(oneDay, estimateHours: nil,
                                                          finishedOn: at(12, 12),
                                                          relativeTo: now, calendar: cal)
                == "Finished. 31.5 hours, 38 pomodoros, 14 days worked, Dec 12")
        #expect(ProjectReadout.finishedAccessibilityValue(ProjectStats(), estimateHours: nil,
                                                          finishedOn: at(12, 12),
                                                          relativeTo: now, calendar: cal)
                == "Finished. 0 minutes, 0 pomodoros, 0 days worked, not started")
    }

    @Test func voiceOverHearsTheCardAsOneSentence() {
        #expect(ProjectReadout.accessibilityValue(busy, estimateHours: 80)
                == "31.5 hours of 80 hours, 38 pomodoros, 14 days worked")
        #expect(ProjectReadout.accessibilityValue(busy, estimateHours: 1)
                == "31.5 hours of 1 hour, 38 pomodoros, 14 days worked")
        var one = ProjectStats()
        one.pomodoros = 1
        one.minutes = 50
        one.daysWorked = 1
        #expect(ProjectReadout.accessibilityValue(one, estimateHours: nil)
                == "50 minutes, 1 pomodoro, 1 day worked")
    }

    @Test func theTrendIsSummarisedForVoiceOver() {
        #expect(ProjectReadout.trendSummary([]) == "No work yet")
        #expect(ProjectReadout.trendSummary([WeekStat(start: at(12, 14), minutes: 390)])
                == "1 week, 6.5 hours in the latest week")
        #expect(ProjectReadout.trendSummary([WeekStat(start: at(12, 7), minutes: 0),
                                             WeekStat(start: at(12, 14), minutes: 45)])
                == "2 weeks, 45 minutes in the latest week")
    }
}
