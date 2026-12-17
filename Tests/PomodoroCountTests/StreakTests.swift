import Testing
import Foundation
@testable import PomodoroCount

/// The streak: consecutive days with at least one pomodoro, ending today —
/// or ending yesterday, because a streak must not read as broken at midnight
/// before today's first pomodoro has had a chance to happen.
@MainActor
@Suite struct StreakTests {

    /// A record at noon `daysAgo` days ago — noon so no timezone arithmetic
    /// can nudge it across a day boundary.
    private func record(daysAgo: Int) -> Record {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: -daysAgo, to: cal.startOfDay(for: Date()))!
        return Record(at: cal.date(byAdding: .hour, value: 12, to: day)!, source: "manual")
    }

    @Test func noRecordsMeansNoStreak() {
        let (m, _) = makeModel()
        #expect(m.streakDays == 0)
    }

    @Test func todayAloneIsAStreakOfOne() {
        let (m, _) = makeModel()
        m.records = [record(daysAgo: 0)]
        #expect(m.streakDays == 1)
    }

    @Test func consecutiveDaysAddUp() {
        let (m, _) = makeModel()
        m.records = [record(daysAgo: 0), record(daysAgo: 1), record(daysAgo: 2)]
        #expect(m.streakDays == 3)
    }

    /// Today being empty doesn't break the streak — it just hasn't grown yet.
    @Test func anOpenTodayKeepsYesterdaysStreakAlive() {
        let (m, _) = makeModel()
        m.records = [record(daysAgo: 1), record(daysAgo: 2), record(daysAgo: 3)]
        #expect(m.streakDays == 3)
    }

    @Test func aGapBreaksTheStreak() {
        let (m, _) = makeModel()
        m.records = [record(daysAgo: 0), record(daysAgo: 2), record(daysAgo: 3)]
        #expect(m.streakDays == 1, "the gap at yesterday cuts the streak to just today")
    }

    @Test func aStreakThatEndedBeforeYesterdayIsOver() {
        let (m, _) = makeModel()
        m.records = [record(daysAgo: 2), record(daysAgo: 3)]
        #expect(m.streakDays == 0)
    }

    @Test func severalRecordsOnOneDayCountOnce() {
        let (m, _) = makeModel()
        m.records = [record(daysAgo: 0), record(daysAgo: 0), record(daysAgo: 1)]
        #expect(m.streakDays == 2)
    }

    // MARK: The rule itself

    /// `Streak.length` on a fixed calendar, so the day it runs on is not an
    /// input.
    private func length(_ days: [Int], today: Int = 10, in cal: Calendar = Self.utc) -> Int {
        func start(_ day: Int) -> Date {
            cal.startOfDay(for: cal.date(from: DateComponents(year: 2026, month: 3, day: day, hour: 12))!)
        }
        return Streak.length(days: Set(days.map(start)), today: start(today), calendar: cal)
    }

    nonisolated private static let utc: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    @Test func theRuleOnAFixedCalendar() {
        #expect(length([]) == 0)
        #expect(length([10]) == 1)
        #expect(length([8, 9, 10]) == 3)
        #expect(length([8, 9]) == 2, "an open today keeps yesterday's run")
        #expect(length([7, 8]) == 0, "a run that ended before yesterday is over")
        #expect(length([6, 8, 9, 10]) == 3, "the gap ends the walk")
        #expect(length([11, 12]) == 0, "days after today are not a run ending today")
    }

    /// A day is not 24 hours. Where DST skips midnight the day starts at
    /// 01:00 (America/Santiago, Sunday 6 Sep 2026), and a walk that steps
    /// back by subtracting a day from that start lands on Saturday 01:00 —
    /// which is no day's start, so the run read as ending there.
    @Test func aRunCrossesADayThatStartsAtOne() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Santiago")!
        func start(_ day: Int) -> Date {
            cal.startOfDay(for: cal.date(from: DateComponents(year: 2026, month: 9, day: day, hour: 12))!)
        }
        #expect(cal.component(.hour, from: start(6)) == 1, "the premise: this day has no midnight")
        let days = Set([4, 5, 6, 7, 8].map(start))
        #expect(Streak.length(days: days, today: start(8), calendar: cal) == 5)
        #expect(Streak.length(days: days, today: start(9), calendar: cal) == 5)
        #expect(Streak.length(days: Set([5, 6].map(start)), today: start(6), calendar: cal) == 2)
    }

    /// The remembered day must give the answer the calendar gives, in any
    /// order, and across the day that starts at 01:00 — where the day
    /// before it is 23 hours long.
    @Test func dayStartsAnswersAsTheCalendarDoes() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Santiago")!
        let base = cal.date(from: DateComponents(year: 2026, month: 9, day: 4))!
        // Every 37 minutes across six days, then the same dates backwards
        // and shuffled together.
        let forward = (0..<240).map { base.addingTimeInterval(Double($0) * 37 * 60) }
        var starts = Streak.DayStarts(calendar: cal)
        for date in forward + forward.reversed() + [forward[200], forward[3], forward[120]] {
            #expect(starts.start(of: date) == cal.startOfDay(for: date))
        }
    }

    // MARK: A weekly target

    /// March 2026 on a Monday-first calendar: weeks start on the 2nd, 9th,
    /// 16th and 23rd.
    private func weeks(_ days: [Int], perWeek: Int, today: Int,
                       firstWeekday: Int = 2) -> Int {
        var cal = Self.utc
        cal.firstWeekday = firstWeekday
        func start(_ day: Int) -> Date {
            cal.startOfDay(for: cal.date(from: DateComponents(year: 2026, month: 3, day: day, hour: 12))!)
        }
        return Streak.weeks(days: Set(days.map(start)), perWeek: perWeek,
                            today: start(today), calendar: cal)
    }

    @Test func weeksThatMetTheTargetAddUp() {
        let three = [2, 3, 4, 9, 11, 13, 16, 17, 18]
        #expect(weeks(three, perWeek: 3, today: 18) == 3)
        #expect(weeks(three, perWeek: 3, today: 22) == 3, "the rest of the week changes nothing")
        #expect(weeks([], perWeek: 3, today: 18) == 0)
    }

    /// The week in progress is today's empty morning writ large: short of
    /// its target it has not been missed yet, and it counts the moment it
    /// is met.
    @Test func aWeekStillInProgressNeitherCountsNorBreaks() {
        let three = [2, 3, 4, 9, 11, 13, 16, 17, 18]
        #expect(weeks(three, perWeek: 3, today: 23) == 3)
        #expect(weeks(three + [23, 24], perWeek: 3, today: 24) == 3)
        #expect(weeks(three + [23, 24, 26], perWeek: 3, today: 26) == 4)
    }

    @Test func aWeekThatFellShortEndsTheRun() {
        // The second week has two days against a target of three.
        #expect(weeks([2, 3, 4, 9, 11, 16, 17, 18], perWeek: 3, today: 22) == 1)
        // Last week missed outright: nothing this week can be a run yet.
        #expect(weeks([2, 3, 4, 9, 11, 13], perWeek: 3, today: 24) == 0)
        #expect(weeks([2, 3, 4, 9, 11, 13, 23, 24, 25], perWeek: 3, today: 25) == 1)
    }

    /// Days, not pomodoros and not a tally: a week is met once, however far
    /// past the target it went.
    @Test func aWeekCountsOnceHoweverManyDaysItHad() {
        #expect(weeks([9, 10, 11, 12, 13, 14, 15, 16], perWeek: 1, today: 16) == 2)
        #expect(weeks([9, 10, 11, 12, 13, 14, 15], perWeek: 6, today: 15) == 1)
    }

    /// Which days share a week is the calendar's call. Saturday the 7th and
    /// Sunday the 8th are one week where it starts on Monday and two where
    /// it starts on Sunday.
    @Test func theWeekIsTheCalendarsWeek() {
        #expect(weeks([7, 8], perWeek: 2, today: 8, firstWeekday: 2) == 1)
        #expect(weeks([7, 8], perWeek: 2, today: 8, firstWeekday: 1) == 0)
    }

    /// The week that begins on the day with no midnight starts at 01:00,
    /// and the walk has to step over it in both directions.
    @Test func weeksCrossTheDayThatStartsAtOne() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Santiago")!
        cal.firstWeekday = 1
        func start(_ month: Int, _ day: Int) -> Date {
            cal.startOfDay(for: cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!)
        }
        let days: Set<Date> = [start(8, 30), start(8, 31), start(9, 6), start(9, 7),
                               start(9, 13), start(9, 14)]
        #expect(Streak.weeks(days: days, perWeek: 2, today: start(9, 14), calendar: cal) == 3)
        // As the days arrived: on the Sunday its week is one day in, and
        // the week before is the run; Monday meets the target.
        let bySunday: Set<Date> = [start(8, 30), start(8, 31), start(9, 6)]
        #expect(Streak.weeks(days: bySunday, perWeek: 2, today: start(9, 6), calendar: cal) == 1)
        #expect(Streak.weeks(days: bySunday.union([start(9, 7)]), perWeek: 2,
                             today: start(9, 7), calendar: cal) == 2)
    }
}
