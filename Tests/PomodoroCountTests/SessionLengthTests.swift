import Testing
import Foundation
@testable import PomodoroCount

@Suite struct SessionLengthTests {

    @Test func aSessionThatRanOutWorkedItsWholeLength() {
        #expect(SessionLength.worked(plannedMinutes: 50, remaining: 0) == 50)
    }

    @Test func aSessionEndedPartWayWorkedThePartThatRan() {
        #expect(SessionLength.worked(plannedMinutes: 50, remaining: 20 * 60) == 30)
    }

    @Test func itRoundsToTheNearestMinute() {
        // 89 seconds in is 1.48 minutes; 91 is 1.52.
        #expect(SessionLength.worked(plannedMinutes: 50, remaining: 50 * 60 - 89) == 1)
        #expect(SessionLength.worked(plannedMinutes: 50, remaining: 50 * 60 - 91) == 2)
    }

    /// The pomodoro was counted, so it cannot weigh nothing.
    @Test func aSessionEndedAtOnceStillWorkedAMinute() {
        #expect(SessionLength.worked(plannedMinutes: 50, remaining: 50 * 60) == 1)
    }

    @Test func moreLeftThanWasPlannedIsStillAMinute() {
        #expect(SessionLength.worked(plannedMinutes: 25, remaining: 99 * 60) == 1)
    }

    /// A countdown found overdue after a sleep reports a negative remainder.
    @Test func anOverdueSessionWorkedNoMoreThanItsLength() {
        #expect(SessionLength.worked(plannedMinutes: 25, remaining: -600) == 25)
    }

    @Test func aPlannedLengthBelowOneIsTreatedAsOne() {
        #expect(SessionLength.worked(plannedMinutes: 0, remaining: 0) == 1)
    }

    /// 49.67 minutes rounds up into the plan, not past it.
    @Test func aSessionNearlyOverRoundsUpToItsLengthAndNoFurther() {
        #expect(SessionLength.worked(plannedMinutes: 50, remaining: 20) == 50)
    }

    /// Not just zero: a negative plan is also treated as one.
    @Test func aNegativePlannedLengthIsTreatedAsOne() {
        #expect(SessionLength.worked(plannedMinutes: -5, remaining: 0) == 1)
    }
}
