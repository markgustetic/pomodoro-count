import Foundation

// MARK: - Projects

/// A project is a `Category` with `project` set, kept in the same
/// `settings.categories` array as everything else. That is the whole design:
/// `resolve`, `todayProgress`, `realignTarget`, `CategoryAdvance`, the goal
/// total, the URL scheme and History's "By category" all walk that array and
/// see a project as a category, so none of them changed. The same reasoning
/// put one-time tasks there (`AppModel+Tasks.swift`).
@MainActor
extension AppModel {

    /// Turns a row into a project, edits its estimate, or — with nil — turns
    /// it back into a category. Returns false and changes nothing for a row
    /// that isn't there or is a one-time task: a task leaves tomorrow and has
    /// no lifetime to keep score over.
    ///
    /// Converting costs nothing either way. Records are keyed by name, so
    /// every pomodoro already logged under this name counts toward the
    /// project the moment it becomes one, and stays in History if it stops
    /// being one. Only the estimate is discarded on the way back.
    @discardableResult
    func setProject(id: UUID, _ info: ProjectInfo?) -> Bool {
        guard let index = settings.categories.firstIndex(where: { $0.id == id }),
              !settings.categories[index].isTask
        else { return false }
        let wanted = info?.normalized
        // No write for no change: every mutation of `settings` is a save.
        guard settings.categories[index].project != wanted else { return true }
        settings.categories[index].project = wanted
        return true
    }

    /// Whether there is anything for History's Projects view to show. The
    /// view is offered only then, so History is unchanged for anyone who has
    /// never made a project.
    var hasProjects: Bool {
        settings.categories.contains(where: \.isProject)
    }

    /// Stats for every project, keyed by normalized name, in one pass over
    /// the records. Thin over `ProjectStats.compute`, which is where the
    /// arithmetic and its tests live.
    func projectStats(now: Date = Date()) -> [String: ProjectStats] {
        let requests = settings.categories.filter(\.isProject).map {
            ProjectStats.Request(name: $0.name,
                                 estimateHours: $0.project?.estimateHours,
                                 endingAt: now)
        }
        return ProjectStats.compute(records: records, requests: requests,
                                    fallbackMinutes: settings.workMinutes)
    }

    /// The one lifetime line a project row's count popover shows, e.g.
    /// "31.5 h of 80 h". nil for a row that isn't a project.
    ///
    /// Takes the row's id as `CategoryProgress` carries it — a UUID string,
    /// or "fallback" for the bucket, which is never a project.
    ///
    /// Called from inside the popover's content closure, on purpose: this is
    /// a pass over every record, and `todayProgress` — which builds the rows
    /// — runs on every model change. Computing it per row there would walk
    /// the whole history for each project on every log, undo and settings
    /// edit. Here it costs a pass only when a popover is actually open.
    func lifetimeLine(forRowID id: String, now: Date = Date()) -> String? {
        guard let category = settings.categories.first(where: { $0.id.uuidString == id }),
              let project = category.project
        else { return nil }
        let stats = ProjectStats.compute(
            records: records,
            requests: [.init(name: category.name, estimateHours: project.estimateHours,
                             endingAt: now)],
            fallbackMinutes: settings.workMinutes)
        return stats[Category.normalized(category.name)].map {
            ProjectReadout.progress($0, estimateHours: project.estimateHours)
        }
    }
}
