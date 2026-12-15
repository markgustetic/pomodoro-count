import Testing
@testable import PomodoroCount

@Suite struct ProjectEstimateTests {

    @Test func anEmptyFieldIsNoEstimate() {
        #expect(ProjectEstimate.parse("") == .empty)
        #expect(ProjectEstimate.parse("   ") == .empty)
    }

    @Test func wholeHoursInRangeAreAccepted() {
        #expect(ProjectEstimate.parse("1") == .hours(1))
        #expect(ProjectEstimate.parse(" 80 ") == .hours(80))
        #expect(ProjectEstimate.parse("9999") == .hours(9999))
    }

    @Test func anythingElseIsInvalid() {
        #expect(ProjectEstimate.parse("0") == .invalid)
        #expect(ProjectEstimate.parse("-3") == .invalid)
        #expect(ProjectEstimate.parse("10000") == .invalid)
        #expect(ProjectEstimate.parse("4.5") == .invalid)
        #expect(ProjectEstimate.parse("abc") == .invalid)
        #expect(ProjectEstimate.parse("80h") == .invalid)
    }

    @Test func valueIsTheHoursOrNothing() {
        #expect(ProjectEstimate.hours(80).value == 80)
        #expect(ProjectEstimate.empty.value == nil)
        #expect(ProjectEstimate.invalid.value == nil)
    }
}
