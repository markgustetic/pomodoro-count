import Foundation

/// What makes a category a project: it keeps score over its whole life, and
/// may have a total to measure that against.
///
/// A struct of its own, rather than a `Bool` and loose fields on `Category`:
/// the kind and its data arrive and leave together, so a category can never
/// carry an estimate or a streak target it has no use for. A project with
/// neither is `ProjectInfo()`, which is not the same as no project.
struct ProjectInfo: Codable, Equatable {
    /// The whole job, in hours. nil for a project with nothing to measure
    /// against — a plain lifetime counter.
    var estimateHours: Int?

    /// How many days a week the project is meant to be worked on, for a
    /// streak counted in weeks. nil is the streak every project had before
    /// this existed: every day, counted in days.
    ///
    /// No schema bump for it, unlike a record's `minutes`: an older build
    /// that rewrites the file drops the key, and what is lost is a setting
    /// the user picks again in two clicks, not history that cannot be
    /// worked out again.
    var streakDaysPerWeek: Int?

    static let estimateRange = 1...9999

    /// 1 to 6. Seven days a week is what "every day" already is, and
    /// offering it twice would mean two streaks that look alike and count
    /// in different units.
    static let streakDaysRange = 1...6

    /// The form the model stores. Below 1 is no estimate at all; above the
    /// cap is the cap. The add form refuses both before they get here; this
    /// is for a value that arrives some other way. The streak target goes
    /// by the same rule.
    var normalized: ProjectInfo {
        ProjectInfo(estimateHours: Self.clampedEstimate(estimateHours),
                    streakDaysPerWeek: Self.clampedStreakDays(streakDaysPerWeek))
    }

    /// The one statement of the rule `normalized` and the decoder both apply,
    /// so the two can never disagree. Static and internal because any other
    /// stored type that carries an estimate has to read it the same way.
    static func clampedEstimate(_ hours: Int?) -> Int? {
        hours.flatMap {
            $0 < estimateRange.lowerBound ? nil : min($0, estimateRange.upperBound)
        }
    }

    /// The estimate's rule, for the streak target: below the range is no
    /// weekly target, above it is the cap. Shared with `FinishedProject`,
    /// which stores the same number.
    static func clampedStreakDays(_ days: Int?) -> Int? {
        days.flatMap {
            $0 < streakDaysRange.lowerBound ? nil : min($0, streakDaysRange.upperBound)
        }
    }

    init(estimateHours: Int? = nil, streakDaysPerWeek: Int? = nil) {
        self.estimateHours = estimateHours
        self.streakDaysPerWeek = streakDaysPerWeek
    }

    /// Clamps on the way in, rather than trusting the file. The synthesized
    /// decoder would load a hand-edited or damaged `data.json` as-is — zero,
    /// a negative, `Int.max` — and later arithmetic multiplies hours by 60,
    /// which traps on overflow. Encoding stays synthesized: what the app
    /// writes is already in range.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        estimateHours = Self.clampedEstimate(
            try container.decodeIfPresent(Int.self, forKey: .estimateHours))
        streakDaysPerWeek = Self.clampedStreakDays(
            try container.decodeIfPresent(Int.self, forKey: .streakDaysPerWeek))
    }
}

/// A project that has been finished: off the Focus tab, its card kept.
///
/// Held in `Settings.finishedProjects`, a list of its own — which is exactly
/// what the one-time-tasks design refused to add, and the difference is the
/// point. A task has to be walked by everything that walks categories. A
/// finished project has to be walked by *nothing*: not `resolve`, not
/// `todayProgress`, not the advance, not the goal total. Left in
/// `settings.categories` behind a `finishedOn`, it would need a filter at
/// every one of those sites, and the one that was missed would put a dead
/// project back in the ranking.
///
/// Its records are untouched and keep its name — the archiving
/// `removeCategory` already does — so its stats come from the same records
/// by the same arithmetic as a live project's.
struct FinishedProject: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var estimateHours: Int?
    /// Kept only so reopening can put the row back as it was.
    var dailyGoal: Int
    /// Likewise: a finished project has no streak, but a reopened one gets
    /// back the target it had. Defaulted last so the existing call sites,
    /// which have none to pass, keep compiling.
    var streakDaysPerWeek: Int?
    var finishedOn: Date

    init(id: UUID = UUID(), name: String, estimateHours: Int?, dailyGoal: Int,
         finishedOn: Date, streakDaysPerWeek: Int? = nil) {
        self.id = id
        self.name = name
        self.estimateHours = estimateHours
        self.dailyGoal = dailyGoal
        self.finishedOn = finishedOn
        self.streakDaysPerWeek = streakDaysPerWeek
    }

    /// Field by field, for the two reasons `ProjectInfo.init(from:)` and
    /// `Settings.init(from:)` each give. The estimate goes through
    /// `ProjectInfo.clampedEstimate`, the one rule for a stored estimate: a
    /// hand-edited 0 or `Int.max` here would reach the same hours-times-60
    /// arithmetic a live project's does, and reopening would carry it back
    /// into the category list. And a missing id or goal is not worth the
    /// whole store: one throwing entry fails `finishedProjects`, which fails
    /// `Settings`, which backs the file up as unreadable. The id only keys
    /// SwiftUI; a goal of 1 is what a newly added row gets. The name and the
    /// date stay required — without them there is no card to show.
    /// Encoding stays synthesized: what the app writes is already in range.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id            = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name          = try c.decode(String.self, forKey: .name)
        estimateHours = ProjectInfo.clampedEstimate(
            try c.decodeIfPresent(Int.self, forKey: .estimateHours))
        dailyGoal     = try c.decodeIfPresent(Int.self, forKey: .dailyGoal) ?? 1
        streakDaysPerWeek = ProjectInfo.clampedStreakDays(
            try c.decodeIfPresent(Int.self, forKey: .streakDaysPerWeek))
        finishedOn    = try c.decode(Date.self, forKey: .finishedOn)
    }
}

/// A named bucket for pomodoros, with an optional daily goal.
///
/// Records reference a category by `name`, never by `id` — re-adding a category
/// with a previous name has to reunite it with that history. `id` exists so
/// SwiftUI list editing and reordering animate correctly.
struct Category: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    /// 0...20. Zero means the category is tracked without a target: its row
    /// shows a bare count and no dots.
    var dailyGoal: Int

    /// Set for a one-time task: the start of the day it was added, which is
    /// the last day it lives. nil for a standing category. Stored as the
    /// *start of the day it was added* — not the day after — so the test is
    /// "is today later than that day", which keeps a task visible for the
    /// rest of the day it was created on and not a moment of the next,
    /// including one added at 23:59.
    ///
    /// Optional so the synthesized decoder treats it as `decodeIfPresent` and
    /// every existing data.json loads with its categories standing.
    var expiresOn: Date? = nil

    /// A one-time task: a category that leaves at the next day change.
    var isTask: Bool { expiresOn != nil }

    /// Set for a project. nil for a standing category and for a task — a
    /// task and a project are never the same row (`setProject` refuses a
    /// task, `addTask` sets none).
    ///
    /// Optional so the synthesized decoder treats it as `decodeIfPresent` and
    /// every existing data.json loads with no projects.
    ///
    /// A project's *start* is not stored here. It is the day of the first
    /// record under the name: a stored start would have to be invented for a
    /// category converted after months of use, and could then disagree with
    /// the records it claims to summarise.
    var project: ProjectInfo? = nil

    /// A project: a category that also keeps lifetime hours.
    var isProject: Bool { project != nil }

    /// The form used for uniqueness comparisons. Names are compared
    /// case-insensitively with surrounding whitespace ignored, so "  Work " and
    /// "work" are the same category as far as the user is concerned.
    static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// Where a pomodoro should be filed: a named category, or the bucket.
///
/// There used to be a third case, `.automatic`, meaning "work it out" — for the
/// global hotkey and for a session with no target picked. It differed from
/// `.fallback` only while the bucket could be switched off, when it resolved to
/// a real category instead. That setting is gone and the bucket is always
/// there, so the two cases had identical behaviour and one of them had to go:
/// the panel's label read `.automatic` as "the bucket" while `resolve` sent it
/// somewhere else, and the panel promised a destination it didn't deliver.
enum CategoryTarget: Equatable {
    case fallback
    case named(String)
}

/// One row in the panel: a category, how it is doing today, and how to say so.
struct CategoryProgress: Identifiable {
    let id: String
    let name: String
    let done: Int
    let goal: Int
    /// True for the fallback bucket, whose records carry no category name.
    let isFallback: Bool
    /// True when finished pomodoros land here — idle, paused, running, or
    /// between sessions.
    ///
    /// Not "a session is running and aimed here", which is what this meant
    /// while the target was picked from a dropdown. The rows are now how the
    /// target is chosen, so a row has to show its selection before Start is
    /// pressed; a mark that appears only once a session runs would be absent
    /// at exactly the moment the user is deciding. Whether a session is
    /// *running* is answered by the countdown directly above the list.
    let isTarget: Bool

    /// True for a one-time task. A `var` with a default rather than a `let`,
    /// so the memberwise initialiser the six existing call sites use keeps
    /// working without the argument.
    var isTask: Bool = false

    /// True for a project. Defaulted for the reason `isTask` is: the
    /// memberwise initialiser's existing call sites keep working.
    var isProject: Bool = false

    /// Every pomodoro ever logged to a project, today's included. nil for
    /// anything that isn't one — a category's history is in History, and a
    /// second number on every row would bury the one that says how today is
    /// going. A count only: hours need each record's length and the calendar,
    /// and stay with `ProjectStats`.
    var lifetime: Int? = nil

    /// "38 total", beside the project's name. "total" rather than a bare
    /// number, which next to "2/4" would read as a third part of today's
    /// count. No singular to get wrong: "1 total" is how it is said.
    var lifetimeText: String? { lifetime.map { "\($0) total" } }

    /// Days in a row with a pomodoro for this project, by the header's rule
    /// (`Streak.length`) applied to its records alone — or, for a project
    /// with a weekly target, weeks in a row that met it (`Streak.weeks`).
    /// nil for anything that isn't a project, for the reason `lifetime` is;
    /// zero for a project with no run going.
    var streak: Int? = nil

    /// The project's weekly target, when it has one: `streak` is then in
    /// weeks. nil for a daily streak, in days.
    var streakPerWeek: Int? = nil

    /// The streak when there is one worth a flame — two or more, the
    /// threshold the header uses, in whichever unit it counts — and nil
    /// otherwise, so the row draws nothing rather than "1".
    var streakRun: Int? { streak.flatMap { Streak.isRun($0) ? $0 : nil } }

    /// What sits beside the flame. A daily run is a bare number, as in the
    /// header; a weekly one names its unit, because "6" beside a flame is
    /// read as days everywhere else in the app.
    var streakText: String? {
        streakRun.map { streakPerWeek == nil ? "\($0)" : "\($0) wk" }
    }

    /// A goal of 0 means "no target", so it can never be met.
    var isMet: Bool { goal > 0 && done >= goal }

    /// One dot per goal unit is legible up to 8 and absurd at 20, so beyond
    /// that the row draws a bar in the same space.
    var showsDots: Bool { goal > 0 && goal <= 8 }

    /// What a sighted user sees for the count: `done/goal` once there is a
    /// goal, or a bare `done` for a goal-less category. Shared by the row's
    /// trailing column and `CategoryCountPopover`, which the design requires
    /// to show the same text — one rule instead of two copies that could
    /// silently drift apart. `done` is deliberately not clamped to `goal`: it
    /// can exceed it, and the text should keep growing ("100/20"), not clip.
    var countText: String { goal > 0 ? "\(done)/\(goal)" : "\(done)" }

    /// What VoiceOver reads. A met goal and the session-target mark are both
    /// stated here rather than being left to the accent colour — the outline
    /// says it to the eye, this says it on the row itself.
    var accessibilityValue: String {
        let target = isTarget ? ", session target" : ""
        // Said here, not left to the sun glyph — the glyph is hidden from
        // VoiceOver, so this is the only place it can hear that the row leaves
        // tomorrow.
        let task = isTask ? ", today only" : ""
        // Likewise the flag: the glyph is decoration, this is the statement.
        // The total after the word that says what it is a total of, and the
        // streak after that — the flame is hidden from VoiceOver too.
        let project = (isProject ? ", project" : "")
            + (lifetime.map { ", \($0) in total" } ?? "")
            + (streakRun.map { run in
                guard let perWeek = streakPerWeek else { return ", \(run) day streak" }
                return ", \(run) week streak at \(perWeek) \(perWeek == 1 ? "day" : "days") a week"
            } ?? "")
        guard goal > 0 else {
            return "\(done) \(done == 1 ? "pomodoro" : "pomodoros")" + target + task + project
        }
        return "\(done) of \(goal) pomodoros" + (isMet ? ", goal met" : "") + target + task + project
    }
}

/// One row of the History breakdown.
struct CategoryTotal: Identifiable {
    let id: String
    let name: String
    let count: Int
}
