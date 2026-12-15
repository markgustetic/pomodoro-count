import Foundation

/// A number of minutes as the text a project card shows.
///
/// Three bands, chosen for what is still worth reading at each size: minutes
/// while a project is under an hour old ("0.4 h" tells nobody anything), one
/// decimal up to a hundred hours, whole hours beyond — by then a tenth of an
/// hour is under a thousandth of the total. Pure and here so every card, the
/// count popover and VoiceOver agree, and so the band edges are tested.
enum HoursFormat {

    /// "45 min", "31.5 h", "3 h", "128 h".
    static func text(minutes: Int) -> String {
        let minutes = max(0, minutes)
        if minutes < 60 { return "\(minutes) min" }
        return number(minutes) + " h"
    }

    /// The same, with the unit spelled out. VoiceOver reads "h" as a letter.
    static func spoken(minutes: Int) -> String {
        let minutes = max(0, minutes)
        if minutes < 60 { return "\(minutes) \(minutes == 1 ? "minute" : "minutes")" }
        let number = number(minutes)
        return number + (number == "1" ? " hour" : " hours")
    }

    /// Hours as digits, for a total of at least sixty minutes.
    private static func number(_ minutes: Int) -> String {
        let hours = Double(minutes) / 60
        let tenths = (hours * 10).rounded() / 10
        // On the rounded value, not the raw one: 99.98 hours rounds to 100.0
        // at one decimal, and testing the raw hours would print "100.0".
        if tenths >= 100 { return String(Int(hours.rounded())) }
        // The decimal separator is "." in every locale, deliberately and for
        // good: one short form — "31.5 h" — everywhere, independent of the
        // machine's locale just as the CSV export is. `String(format:)` without a
        // locale is what guarantees it; don't swap in a locale-aware
        // formatter for this one call and leave the rest of the app on ".".
        // A whole number drops its ".0" — "3 h", not "3.0 h".
        return tenths == tenths.rounded() ? String(Int(tenths)) : String(format: "%.1f", tenths)
    }
}
