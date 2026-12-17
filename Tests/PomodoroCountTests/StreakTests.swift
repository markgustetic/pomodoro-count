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
}
