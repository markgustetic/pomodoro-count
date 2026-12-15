import Foundation

/// How long a focus session that was ended early actually ran.
///
/// The cup button counts a session as done wherever it is pressed, and the
/// *count* should say so — one pomodoro. The *hours* should not: a project's
/// total is a claim about time spent, and a 50-minute session ended at 30 put
/// 30 minutes into it. Pure and here rather than inline in `restNow()` so the
/// rounding and the floor are tested, not eyeballed.
enum SessionLength {

    /// Minutes worked, given the planned length and the seconds still on the
    /// clock. Rounded to the nearest minute and clamped to `1...planned`:
    /// at least one, because the pomodoro was counted and cannot weigh
    /// nothing; at most the plan, because this function does not trust its
    /// input — a remainder below zero or above the plan must still give an
    /// answer between 1 and the plan.
    ///
    /// Nearest, not down or up: over many sessions ended early the rounding
    /// errors cancel, where truncating would steadily undercount a project's
    /// hours and rounding up would steadily overcount them.
    static func worked(plannedMinutes: Int, remaining: TimeInterval) -> Int {
        let planned = max(1, plannedMinutes)
        let elapsedMinutes = (Double(planned * 60) - remaining) / 60
        return min(planned, max(1, Int(elapsedMinutes.rounded())))
    }
}
