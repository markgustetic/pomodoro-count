import Testing
@testable import PomodoroCount

@Suite struct HoursFormatTests {

    @Test func underAnHourIsMinutes() {
        #expect(HoursFormat.text(minutes: 0) == "0 min")
        #expect(HoursFormat.text(minutes: 45) == "45 min")
        #expect(HoursFormat.text(minutes: 59) == "59 min")
    }

    @Test func fromAnHourItIsHoursToOneDecimal() {
        #expect(HoursFormat.text(minutes: 90) == "1.5 h")
        #expect(HoursFormat.text(minutes: 1890) == "31.5 h")
        #expect(HoursFormat.text(minutes: 100) == "1.7 h")
    }

    /// "3.0 h" is noise; "3 h" is the same fact.
    /// Rounded to the nearest tenth, with "." whatever the locale.
    @Test func tenthsRoundToTheNearest() {
        #expect(HoursFormat.text(minutes: 63) == "1.1 h")
        #expect(HoursFormat.text(minutes: 89) == "1.5 h")
    }

    @Test func aWholeNumberOfHoursDropsTheDecimal() {
        #expect(HoursFormat.text(minutes: 60) == "1 h")
        #expect(HoursFormat.text(minutes: 180) == "3 h")
        #expect(HoursFormat.text(minutes: 62) == "1 h")
    }

    @Test func fromAHundredHoursItIsWholeHours() {
        #expect(HoursFormat.text(minutes: 6000) == "100 h")
        #expect(HoursFormat.text(minutes: 7690) == "128 h")
    }

    /// 99.98 hours rounds to 100.0 at one decimal, and must not print "100.0".
    @Test func justUnderAHundredDoesNotPrintADecimalHundred() {
        #expect(HoursFormat.text(minutes: 5999) == "100 h")
        #expect(HoursFormat.text(minutes: 5990) == "99.8 h")
    }

    @Test func aNegativeTotalReadsAsNothing() {
        #expect(HoursFormat.text(minutes: -30) == "0 min")
    }

    @Test func spokenSpellsTheUnit() {
        #expect(HoursFormat.spoken(minutes: 1) == "1 minute")
        #expect(HoursFormat.spoken(minutes: 45) == "45 minutes")
        #expect(HoursFormat.spoken(minutes: 60) == "1 hour")
        #expect(HoursFormat.spoken(minutes: 1890) == "31.5 hours")
        #expect(HoursFormat.spoken(minutes: 7690) == "128 hours")
    }
}
