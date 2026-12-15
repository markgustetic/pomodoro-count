import Testing
import Foundation
@testable import PomodoroCount

/// Every date here is built in one fixed calendar — UTC, weeks starting on
/// Monday — so no assertion depends on the zone or region of the machine
/// running it. "Now" is Tuesday 15 December 2026, midday; its week began on
/// Monday the 14th.
@Suite struct ProjectStatsTests {

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        c.locale = Locale(identifier: "en_US")
        return c
    }

    private func at(_ month: Int, _ day: Int, hour: Int = 10, year: Int = 2026) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private var now: Date { at(12, 15, hour: 12) }

    private func rec(_ date: Date, _ category: String? = "Thesis", minutes: Int? = 50) -> Record {
        Record(at: date, source: "manual", category: category, minutes: minutes)
    }

    private func stats(_ records: [Record], estimate: Int? = nil, endingAt: Date? = nil,
                       fallback: Int = 50) -> ProjectStats {
        ProjectStats.compute(
            records: records,
            requests: [.init(name: "Thesis", estimateHours: estimate, endingAt: endingAt ?? now)],
            fallbackMinutes: fallback, calendar: cal)["thesis"]!
    }

    // MARK: Totals

    @Test func aProjectWithNoRecordsIsAllZero() {
        let s = stats([])
        #expect(s.pomodoros == 0)
        #expect(s.minutes == 0)
        #expect(s.daysWorked == 0)
        #expect(s.firstDay == nil)
        #expect(s.lastDay == nil)
        #expect(s.weeks.isEmpty)
        #expect(s.paceMinutesPerWeek == nil)
        #expect(s.outlook == .noEstimate)
    }

    /// A record from before lengths were kept is priced at the Focus setting.
    @Test func aRecordWithNoLengthIsPricedAtTheFallback() {
        let s = stats([rec(at(12, 15), minutes: nil), rec(at(12, 15), minutes: nil)], fallback: 25)
        #expect(s.minutes == 50)
        #expect(s.pomodoros == 2)
    }

    @Test func aStoredLengthIgnoresTheFallback() {
        let s = stats([rec(at(12, 15), minutes: 25), rec(at(12, 15), minutes: 30)], fallback: 50)
        #expect(s.minutes == 55)
    }

    /// One project can hold both kinds: stored lengths count as stored, the
    /// rest at the fallback.
    @Test func storedAndUnstoredLengthsMix() {
        let s = stats([rec(at(12, 15), minutes: 25), rec(at(12, 14), minutes: nil),
                       rec(at(12, 15), minutes: 30)], fallback: 50)
        #expect(s.minutes == 105)
        #expect(s.pomodoros == 3)
    }

    @Test func daysWorkedCountsCalendarDays() {
        let s = stats([rec(at(12, 14, hour: 23)), rec(at(12, 15, hour: 0)), rec(at(12, 15))])
        #expect(s.pomodoros == 3)
        #expect(s.daysWorked == 2)
        #expect(s.firstDay == at(12, 14, hour: 0))
        #expect(s.lastDay == at(12, 15, hour: 0))
    }

    /// "This week" is today and the six days before, the same week
    /// `AppModel.weekCount` uses — not the calendar week.
    @Test func todayAndTheTrailingWeek() {
        let s = stats([rec(at(12, 15)), rec(at(12, 9)), rec(at(12, 8))])
        #expect(s.minutes == 150)
        #expect(s.minutesToday == 50)
        #expect(s.minutesThisWeek == 100)
    }

    // MARK: Several projects

    @Test func onePassServesEveryProjectAskedFor() {
        let records = [rec(at(12, 15), "Thesis"), rec(at(12, 14), " thesis "),
                       rec(at(12, 15), "Site"), rec(at(12, 15), nil), rec(at(12, 15), "Other")]
        let result = ProjectStats.compute(
            records: records,
            requests: [.init(name: "Thesis", estimateHours: nil, endingAt: now),
                       .init(name: "Site", estimateHours: nil, endingAt: now)],
            fallbackMinutes: 50, calendar: cal)
        #expect(result.count == 2)
        #expect(result["thesis"]?.pomodoros == 2)
        #expect(result["site"]?.pomodoros == 1)
    }

    // MARK: Weeks

    /// A stall has to be a visible gap, so idle weeks are present at zero.
    @Test func idleWeeksAreFilledWithZero() {
        let s = stats([rec(at(12, 1)), rec(at(12, 15))])
        #expect(s.weeks == [
            WeekStat(start: at(11, 30, hour: 0), minutes: 50),
            WeekStat(start: at(12, 7, hour: 0), minutes: 0),
            WeekStat(start: at(12, 14, hour: 0), minutes: 50),
        ])
        #expect(!s.weeksTruncated)
    }

    @Test func onlyTheLastTwentySixWeeksAreKept() {
        let first = cal.date(byAdding: .weekOfYear, value: -40, to: now)!
        let s = stats([rec(first), rec(at(12, 15))])
        #expect(s.weeks.count == 26)
        #expect(s.weeksTruncated)
        #expect(s.weeks.last?.start == at(12, 14, hour: 0))
        #expect(s.weeks.first?.start
                == cal.date(byAdding: .weekOfYear, value: -25, to: at(12, 14, hour: 0)))
        // Truncation is about the trend only: the totals keep everything.
        #expect(s.pomodoros == 2)
    }

    /// Exactly the cap is shown whole; one week more and the oldest goes.
    @Test func twentySixWeeksAreKeptWholeAndTwentySevenAreNot() {
        let monday = at(12, 14)
        let s26 = stats([rec(cal.date(byAdding: .weekOfYear, value: -25, to: monday)!),
                         rec(at(12, 15))])
        #expect(s26.weeks.count == 26)
        #expect(!s26.weeksTruncated)
        let s27 = stats([rec(cal.date(byAdding: .weekOfYear, value: -26, to: monday)!),
                         rec(at(12, 15))])
        #expect(s27.weeks.count == 26)
        #expect(s27.weeksTruncated)
        #expect(s27.weeks.first?.minutes == 0)
    }

    // MARK: Pace

    /// Two days old: averaged over a week, never over two days — two good
    /// days must not project a year of them.
    @Test func aProjectYoungerThanAWeekIsPacedOverAWeek() {
        let s = stats([rec(at(12, 14)), rec(at(12, 14)), rec(at(12, 15))])
        #expect(s.paceMinutesPerWeek == 150)
    }

    /// Fourteen days old (2–15 December inclusive): averaged over its life.
    @Test func aProjectYoungerThanFourWeeksIsPacedOverItsLife() {
        let records = Array(repeating: rec(at(12, 2)), count: 6)
            + Array(repeating: rec(at(12, 10)), count: 6)
        #expect(stats(records).paceMinutesPerWeek == 300)
    }

    /// Older than four weeks: the trailing 28 days, 18 November onward.
    @Test func anOlderProjectIsPacedOverTheLastFourWeeks() {
        let records = Array(repeating: rec(at(10, 1)), count: 10)
            + [rec(at(11, 17))]
            + Array(repeating: rec(at(11, 18)), count: 12)
            + Array(repeating: rec(at(12, 1)), count: 12)
        #expect(stats(records).paceMinutesPerWeek == 300)
    }

    // MARK: Outlook

    @Test func withNoEstimateThereIsNoOutlook() {
        #expect(stats([rec(at(12, 15))]).outlook == .noEstimate)
    }

    /// 150 minutes done at 150 a week, 10 hours estimated: 450 minutes left
    /// is three weeks, so 5 January.
    @Test func workLeftAtARecentPaceIsProjected() {
        let s = stats([rec(at(12, 14)), rec(at(12, 14)), rec(at(12, 15))], estimate: 10)
        #expect(s.outlook == .projected(at(1, 5, hour: 0, year: 2027)))
    }

    /// 450 minutes in a week is 64.3 a day; 150 left is 2.33 days, which
    /// must name the 18th, not the 17th — a day the work could not be done by.
    @Test func aProjectedFinishRoundsUpToAWholeDay() {
        let s = stats([rec(at(12, 15), minutes: 450)], estimate: 10)
        #expect(s.outlook == .projected(at(12, 18, hour: 0)))
    }

    /// 3 minutes in the last 28 days is 0.75 a week, shown as 1. 56 minutes
    /// left at 0.75 is 523 days; at the rounded 1 it would be 392.
    @Test func theFinishIsProjectedFromTheUnroundedPace() {
        let s = stats([rec(at(10, 1), minutes: 1), rec(at(12, 15), minutes: 3)], estimate: 1)
        #expect(s.paceMinutesPerWeek == 1)
        #expect(s.outlook == .projected(cal.date(byAdding: .day, value: 523,
                                                 to: at(12, 15, hour: 0))!))
    }

    /// 9999 hours at a minute a week would be "around Dec 30, 13524".
    @Test func aFinishCenturiesAwayIsFarOff() {
        let s = stats([rec(at(12, 15), minutes: 1)], estimate: 9999)
        #expect(s.outlook == .farOff)
    }

    /// 420 minutes this week is 60 a day. Fifteen December 2026 to 2031 is
    /// 1826 days (2028 is a leap year): 1833 hours leaves exactly that many
    /// days of work, 1834 one more.
    @Test func fiveYearsIsTheEdgeOfAProjection() {
        let inside = stats([rec(at(12, 15), minutes: 420)], estimate: 1833)
        #expect(inside.outlook == .projected(at(12, 15, hour: 0, year: 2031)))
        let outside = stats([rec(at(12, 15), minutes: 420)], estimate: 1834)
        #expect(outside.outlook == .farOff)
    }

    @Test func workLeftAndNoneOfItRecentIsStalled() {
        let s = stats([rec(at(10, 1))], estimate: 10)
        #expect(s.paceMinutesPerWeek == 0)
        #expect(s.outlook == .stalled)
    }

    /// A quarter of a minute a week rounds to a pace of 0 but is still work:
    /// the card must be able to tell that from none at all.
    @Test func workTooSmallToRoundIsStillRecentWork() {
        let tiny = stats([rec(at(10, 1), minutes: 1), rec(at(12, 15), minutes: 1)], estimate: 10)
        #expect(tiny.paceMinutesPerWeek == 0)
        #expect(tiny.hasRecentWork)
        #expect(tiny.outlook != .stalled)

        let idle = stats([rec(at(10, 1))], estimate: 10)
        #expect(!idle.hasRecentWork)
        #expect(!stats([]).hasRecentWork)
    }

    @Test func anEstimateWithNothingLoggedIsStalled() {
        #expect(stats([], estimate: 10).outlook == .stalled)
    }

    @Test func meetingTheEstimateExactlyIsReached() {
        let s = stats(Array(repeating: rec(at(12, 15)), count: 12), estimate: 10)
        #expect(s.outlook == .reached(overMinutes: 0))
    }

    @Test func goingPastTheEstimateSaysByHowMuch() {
        let s = stats(Array(repeating: rec(at(12, 15)), count: 13), estimate: 10)
        #expect(s.outlook == .reached(overMinutes: 50))
    }

    // MARK: A project that has ended

    /// A finished project is measured to the day it finished, not to today.
    @Test func statsEndWhereTheProjectDid() {
        let s = stats([rec(at(11, 3)), rec(at(11, 10))], endingAt: at(11, 12, hour: 12))
        #expect(s.weeks == [
            WeekStat(start: at(11, 2, hour: 0), minutes: 50),
            WeekStat(start: at(11, 9, hour: 0), minutes: 50),
        ])
        #expect(s.minutesToday == 0)
        #expect(s.minutesThisWeek == 50)
        #expect(s.lastDay == at(11, 10, hour: 0))
    }

    /// Can't happen through the app — a finished name takes no new records —
    /// but a hand-edited file or a clock change can do it. The totals count
    /// the record; the trend still ends at the week of the end, because one
    /// bogus future date must not drag the 26-week window off the real weeks.
    @Test func aRecordAfterTheEndCountsButTheTrendEndsAtTheEnd() {
        let s = stats([rec(at(11, 3)), rec(at(11, 20))], endingAt: at(11, 12, hour: 12))
        #expect(s.minutes == 100)
        #expect(s.pomodoros == 2)
        #expect(s.weeks.last?.start == at(11, 9, hour: 0))
        #expect(s.weeks.map(\.minutes) == [50, 0])
    }

    /// The same, a long way off: a record years ahead must not empty the
    /// trend of every real week.
    @Test func aFarFutureRecordDoesNotHideTheRealTrend() {
        let s = stats([rec(at(12, 1)), rec(at(12, 15)), rec(at(3, 1, year: 2031))])
        #expect(s.pomodoros == 3)
        #expect(s.weeks.count == 3)
        #expect(s.weeks.last == WeekStat(start: at(12, 14, hour: 0), minutes: 50))
        #expect(!s.weeksTruncated)
    }

    // MARK: Calendars with awkward weeks

    /// In Santiago the clocks went forward at midnight on Sunday 6 September
    /// 2026, so with Sunday-first weeks that week starts at 01:00. Stepping
    /// seven days from there kept every later cursor at 01:00 while every
    /// later week's key was 00:00, and the rest of the trend read zero.
    private var santiago: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Santiago")!
        c.firstWeekday = 1
        c.locale = Locale(identifier: "en_US")
        return c
    }

    private func santiagoStats(endingAt: DateComponents) -> (ProjectStats, Calendar) {
        let c = santiago
        // A 60-minute record each Sunday at noon, 16 August to 18 October:
        // ten Sundays, ten weeks, the fourth of them the one the change began.
        let records = (0..<10).map { i in
            Record(at: c.date(from: DateComponents(year: 2026, month: 8, day: 16 + 7 * i,
                                                   hour: 12))!,
                   source: "manual", category: "Thesis", minutes: 60)
        }
        let s = ProjectStats.compute(
            records: records,
            requests: [.init(name: "Thesis", estimateHours: nil,
                             endingAt: c.date(from: endingAt)!)],
            fallbackMinutes: 50, calendar: c)["thesis"]!
        return (s, c)
    }

    @Test func aWeekStartingAtASkippedMidnightDoesNotZeroTheRestOfTheTrend() {
        let (s, c) = santiagoStats(endingAt: DateComponents(year: 2026, month: 10, day: 21,
                                                            hour: 12))
        #expect(s.minutes == 600)
        #expect(s.weeks.count == 10)
        #expect(s.weeks.allSatisfy { $0.minutes == 60 })
        #expect(s.weeks.map(\.minutes).reduce(0, +) == s.minutes)
        #expect(s.weeks.last?.start
                == c.dateInterval(of: .weekOfYear,
                                  for: c.date(from: DateComponents(year: 2026, month: 10,
                                                                   day: 18, hour: 12))!)?.start)
        #expect(s.daysWorked == 10)
    }

    /// The day sums across the same change: today is the day that starts at
    /// 01:00, and the trailing seven days around it miss nothing and double
    /// nothing.
    @Test func dayTotalsAreRightAcrossASkippedMidnight() {
        let (onTheDay, _) = santiagoStats(endingAt: DateComponents(year: 2026, month: 9, day: 6,
                                                                   hour: 18))
        #expect(onTheDay.minutesToday == 60)
        #expect(onTheDay.minutesThisWeek == 60)
        #expect(onTheDay.daysWorked == 10)

        let (sixDaysOn, _) = santiagoStats(endingAt: DateComponents(year: 2026, month: 9, day: 12,
                                                                    hour: 18))
        #expect(sixDaysOn.minutesToday == 0)
        #expect(sixDaysOn.minutesThisWeek == 60)

        let (sevenDaysOn, _) = santiagoStats(endingAt: DateComponents(year: 2026, month: 9,
                                                                      day: 13, hour: 18))
        #expect(sevenDaysOn.minutesToday == 60)
        #expect(sevenDaysOn.minutesThisWeek == 60)
    }

    /// The rolling windows count back from today in whole days. On the day a
    /// skipped midnight starts at 01:00, counting back six days from there
    /// landed on 01:00 too, past the 00:00 key of the window's first day —
    /// so a Monday record fell out of "last 7 days", out of the pace, and
    /// the outlook read stalled with work done six days ago.
    @Test func theWindowKeepsItsFirstDayOnASkippedMidnight() {
        let c = santiago
        let monday = c.date(from: DateComponents(year: 2026, month: 8, day: 31, hour: 12))!
        func measured(on day: Int) -> ProjectStats {
            ProjectStats.compute(
                records: [Record(at: monday, source: "manual", category: "Thesis", minutes: 60)],
                requests: [.init(name: "Thesis", estimateHours: 10,
                                 endingAt: c.date(from: DateComponents(year: 2026, month: 9,
                                                                       day: day, hour: 18))!)],
                fallbackMinutes: 50, calendar: c)["thesis"]!
        }
        let saturday = measured(on: 5)
        #expect(saturday.minutesThisWeek == 60)

        let sunday = measured(on: 6)
        #expect(sunday.minutesThisWeek == 60)
        #expect(sunday.paceMinutesPerWeek == 60)
        #expect(sunday.hasRecentWork)
        #expect(sunday.outlook != .stalled)
    }

    /// With Sunday-first weeks a Sunday opens its week rather than closing
    /// the one before.
    @Test func aSundayFirstCalendarBucketsSundayIntoTheWeekItStarts() {
        var c = cal
        c.firstWeekday = 1
        let sunday = c.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 10))!
        let saturday = c.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10))!
        let s = ProjectStats.compute(
            records: [rec(saturday), rec(sunday)],
            requests: [.init(name: "Thesis", estimateHours: nil, endingAt: now)],
            fallbackMinutes: 50, calendar: c)["thesis"]!
        #expect(s.weeks == [
            WeekStat(start: c.date(from: DateComponents(year: 2026, month: 12, day: 6))!,
                     minutes: 50),
            WeekStat(start: c.date(from: DateComponents(year: 2026, month: 12, day: 13))!,
                     minutes: 50),
        ])
    }

    // MARK: Progress

    @Test func fractionOfTheEstimateStopsAtOne() {
        #expect(stats(Array(repeating: rec(at(12, 15)), count: 6)).fraction(ofEstimateHours: 10) == 0.5)
        #expect(stats(Array(repeating: rec(at(12, 15)), count: 20)).fraction(ofEstimateHours: 10) == 1)
        #expect(stats([]).fraction(ofEstimateHours: 10) == 0)
    }
}
