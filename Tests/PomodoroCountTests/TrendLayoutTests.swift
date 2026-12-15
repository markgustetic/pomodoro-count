import Testing
import Foundation
import CoreGraphics
@testable import PomodoroCount

/// A project trend's grid: `ProjectStats.maxWeeks` equal slots with the
/// weeks right-aligned, so the latest week is always the last slot and a
/// young project has empty lead-in on the left. A 260pt strip makes every
/// slot exactly 10pt, so the arithmetic below is readable.
@Suite struct TrendLayoutTests {

    private let width: CGFloat = 260
    private let slots = 26

    @Test func theLeadInHoversNothing() {
        // Four weeks filled: slots 0...21 are lead-in, 22...25 are weeks.
        #expect(TrendLayout.week(atX: 0, width: width, slots: slots, filled: 4) == nil)
        #expect(TrendLayout.week(atX: 219.9, width: width, slots: slots, filled: 4) == nil)
    }

    @Test func theFirstFilledSlotIsWeekZero() {
        #expect(TrendLayout.week(atX: 220, width: width, slots: slots, filled: 4) == 0)
        #expect(TrendLayout.week(atX: 225, width: width, slots: slots, filled: 4) == 0)
    }

    @Test func theLastSlotIsTheLastWeek() {
        #expect(TrendLayout.week(atX: 255, width: width, slots: slots, filled: 4) == 3)
        #expect(TrendLayout.week(atX: 255, width: width, slots: slots, filled: 11) == 10)
    }

    @Test func theStripsEdges() {
        #expect(TrendLayout.week(atX: width - 0.001, width: width, slots: slots, filled: 4) == 3)
        #expect(TrendLayout.week(atX: width, width: width, slots: slots, filled: 4) == nil)
        #expect(TrendLayout.week(atX: -0.001, width: width, slots: slots, filled: 26) == nil)
        #expect(TrendLayout.week(atX: 0, width: width, slots: slots, filled: 26) == 0)
    }

    /// Half a year or more: the strip is all weeks, no lead-in.
    @Test func aFullGridHasNoLeadIn() {
        for slot in 0..<slots {
            let x = CGFloat(slot) * 10 + 5
            #expect(TrendLayout.week(atX: x, width: width, slots: slots, filled: 26) == slot)
        }
    }

    /// A one-week project is one slot at the right, not one slab.
    @Test func aSingleWeekIsTheLastSlotOnly() {
        #expect(TrendLayout.week(atX: 255, width: width, slots: slots, filled: 1) == 0)
        #expect(TrendLayout.week(atX: 245, width: width, slots: slots, filled: 1) == nil)
        #expect(TrendLayout.centerX(ofWeek: 0, width: width, slots: slots, filled: 1) == 255)
    }

    @Test func noWeeksHoversNothing() {
        for x in stride(from: CGFloat(0), to: width, by: 5) {
            #expect(TrendLayout.week(atX: x, width: width, slots: slots, filled: 0) == nil)
        }
        #expect(TrendLayout.centerX(ofWeek: 0, width: width, slots: slots, filled: 0) == nil)
    }

    /// The preview's forced hover puts the tooltip at a week's centre: it
    /// must land past the lead-in, on the bar it names.
    @Test func aWeeksCentreRoundTripsBackToItsWeek() {
        for filled in [1, 4, 11, 26] {
            for week in 0..<filled {
                let x = TrendLayout.centerX(ofWeek: week, width: width, slots: slots, filled: filled)
                #expect(x != nil)
                #expect(TrendLayout.week(atX: x!, width: width, slots: slots, filled: filled) == week)
            }
        }
    }

    @Test func theFirstWeeksCentreIsPastTheLeadIn() {
        #expect(TrendLayout.centerX(ofWeek: 0, width: width, slots: slots, filled: 11) == 155)
        #expect(TrendLayout.centerX(ofWeek: 10, width: width, slots: slots, filled: 11) == 255)
    }

    @Test func thereIsNoCentreForAWeekThatIsNotThere() {
        #expect(TrendLayout.centerX(ofWeek: 4, width: width, slots: slots, filled: 4) == nil)
        #expect(TrendLayout.centerX(ofWeek: -1, width: width, slots: slots, filled: 4) == nil)
    }

    @Test func aDegenerateStripHoversNothing() {
        #expect(TrendLayout.week(atX: 0, width: 0, slots: slots, filled: 4) == nil)
        #expect(TrendLayout.week(atX: 0, width: width, slots: 0, filled: 0) == nil)
        // More weeks than slots cannot come from `ProjectStats`; refuse it
        // rather than map a slot to the wrong week.
        #expect(TrendLayout.week(atX: 5, width: width, slots: slots, filled: 27) == nil)
    }
}
