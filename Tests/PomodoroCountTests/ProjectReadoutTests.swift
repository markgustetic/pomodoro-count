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

    /// 38 pomodoros, 31.5 hours, 14 days, started 3 November.
    private var busy: ProjectStats {
        var s = ProjectStats()
        s.pomodoros = 38
        s.minutes = 1890
        s.daysWorked = 14
        s.firstDay = at(11, 3)
        s.lastDay = at(12, 15)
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

    @Test func recentNamesTodayAndTheWeek() {
        #expect(ProjectReadout.recent(busy) == "1.7 h today · 6.5 h this week")
        #expect(ProjectReadout.recent(ProjectStats()) == "0 min today · 0 min this week")
    }

    @Test func spanOfALiveProjectIsItsStart() {
        #expect(ProjectReadout.span(busy, finishedOn: nil, relativeTo: now, calendar: cal)
                == "Started Nov 3")
    }

    @Test func spanOfAFinishedProjectIsBothEnds() {
        #expect(ProjectReadout.span(busy, finishedOn: at(12, 12), relativeTo: now, calendar: cal)
                == "Nov 3 – Dec 12")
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
        #expect(ProjectReadout.span(old, finishedOn: at(4, 9, year: 2025),
                                    relativeTo: now, calendar: cal)
                == "Mar 3, 2025 – Apr 9, 2025")
    }

    @Test func paceIsHoursAWeek() {
        #expect(ProjectReadout.pace(busy) == "5.2 h a week")
        #expect(ProjectReadout.pace(ProjectStats()) == nil)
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

    @Test func voiceOverHearsTheCardAsOneSentence() {
        #expect(ProjectReadout.accessibilityValue(busy, estimateHours: 80)
                == "31.5 hours of 80, 38 pomodoros, 14 days worked")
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
                == "1 week, 6.5 hours in the most recent")
        #expect(ProjectReadout.trendSummary([WeekStat(start: at(12, 7), minutes: 0),
                                             WeekStat(start: at(12, 14), minutes: 45)])
                == "2 weeks, 45 minutes in the most recent")
    }
}
