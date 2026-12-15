import CoreGraphics

/// The Focus header sparkline's column arithmetic: which bar the pointer is
/// over, and where a bar sits when there is no pointer.
///
/// Pure and free of SwiftUI for the same reason `HeatmapLayout.hitTest` is —
/// a rendered strip isn't assertable, the arithmetic behind it is.
///
/// It deliberately **ignores the gaps the HStack draws**. The strip is 78pt
/// carrying seven capsules with six 3pt gaps, so 18pt of it — nearly a
/// quarter — is not capsule at all, and a zero-count day is a 3pt stub.
/// Hit-testing the drawn shape would make a day off unreachable, which is
/// exactly the value a reader cannot guess by eye, and would blink the card
/// off in every gap the pointer crossed. Equal columns put a boundary within
/// just over 1pt of the true capsule edge, worst case at the two ends and
/// exact in the middle; that is what "nearest bar" means, not an error.
enum SparklineLayout {

    /// The bar index under `x`, or nil outside the strip.
    static func index(atX x: CGFloat, width: CGFloat, count: Int) -> Int? {
        guard count > 0, width > 0, x >= 0, x < width else { return nil }
        // The `min` guards the floating-point case where x/column rounds up
        // to `count` at the last representable x below `width`.
        return min(count - 1, Int(x / (width / CGFloat(count))))
    }

    /// The horizontal centre of a column, in the strip's coordinates —
    /// `index` run backwards.
    ///
    /// A headless render has no pointer, so this is where `--hover-graph`
    /// puts the tooltip. It derives the column width the same way `index`
    /// does, so the two cannot disagree about where a bar is; a round-trip
    /// test pins that.
    static func centerX(ofColumn index: Int, width: CGFloat, count: Int) -> CGFloat? {
        guard count > 0, width > 0, (0..<count).contains(index) else { return nil }
        return (CGFloat(index) + 0.5) * (width / CGFloat(count))
    }
}

/// A project trend's grid: a fixed number of equal slots
/// (`ProjectStats.maxWeeks`) with the weeks **right-aligned** — the latest
/// week in the last slot, empty lead-in slots on the left for a project
/// younger than the grid.
///
/// Fixed so that a bar is the same width on every card and every card's
/// last slot is the same week: dividing the strip by the project's own week
/// count made a four-week project four full-width slabs beside another
/// card's twenty-six slivers, and a young project looked as substantial as
/// an old one. The lead-in is what keeps "had not started" apart from "a
/// week with no work", which has a stub of its own.
///
/// Columns are `SparklineLayout`'s equal columns over the slots, gaps
/// ignored, for the reasons given there; this only adds the offset. Pure
/// and tested for the same reason that is.
enum TrendLayout {

    /// The week index (0 = the project's first shown week) under `x`, or
    /// nil in the lead-in and outside the strip. More weeks than slots
    /// cannot come from `ProjectStats` and answers nil rather than mapping a
    /// slot to the wrong week.
    static func week(atX x: CGFloat, width: CGFloat, slots: Int, filled: Int) -> Int? {
        guard (0...slots).contains(filled),
              let slot = SparklineLayout.index(atX: x, width: width, count: slots)
        else { return nil }
        let week = slot - (slots - filled)
        return week >= 0 ? week : nil
    }

    /// The horizontal centre of a week's slot — lead-in included — in the
    /// strip's coordinates; `week(atX:)` run backwards. Where
    /// `--hover-graph` puts the tooltip, so it lands over the bar it names
    /// and not over the empty slot that index would be on a full grid.
    static func centerX(ofWeek week: Int, width: CGFloat, slots: Int, filled: Int) -> CGFloat? {
        guard (0...slots).contains(filled), (0..<filled).contains(week) else { return nil }
        return SparklineLayout.centerX(ofColumn: slots - filled + week, width: width, count: slots)
    }
}
