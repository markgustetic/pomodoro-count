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

    @Test func workLeftAndNoneOfItRecentIsStalled() {
        let s = stats([rec(at(10, 1))], estimate: 10)
        #expect(s.paceMinutesPerWeek == 0)
        #expect(s.outlook == .stalled)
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
    /// but a hand-edited file can do it, and the trend must not drop them.
    @Test func aRecordAfterTheEndStillShowsInTheTrend() {
        let s = stats([rec(at(11, 3)), rec(at(11, 20))], endingAt: at(11, 12, hour: 12))
        #expect(s.weeks.last?.start == at(11, 16, hour: 0))
        #expect(s.minutes == 100)
    }

    // MARK: Progress

    @Test func fractionOfTheEstimateStopsAtOne() {
        #expect(stats(Array(repeating: rec(at(12, 15)), count: 6)).fraction(ofEstimateHours: 10) == 0.5)
        #expect(stats(Array(repeating: rec(at(12, 15)), count: 20)).fraction(ofEstimateHours: 10) == 1)
        #expect(stats([]).fraction(ofEstimateHours: 10) == 0)
    }
}
