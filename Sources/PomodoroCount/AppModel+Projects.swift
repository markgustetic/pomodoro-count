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
}
