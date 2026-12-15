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

    /// Whether there is anything for History's Projects view to show — a
    /// live project or a finished one. The view is offered only then, so
    /// History is unchanged for anyone who has never made a project. Finished
    /// ones count, or the view would vanish the moment the last project was
    /// done, taking every card with it.
    var hasProjects: Bool {
        settings.categories.contains(where: \.isProject) || !settings.finishedProjects.isEmpty
    }

    /// Stats for every project, live and finished, keyed by normalized name,
    /// in one pass over the records. Thin over `ProjectStats.compute`, which
    /// is where the arithmetic and its tests live. A live project is measured
    /// to `now`, a finished one to the day it finished.
    ///
    /// The keys cannot collide through the app — a finished project's name is
    /// reserved (`isFinishedProjectName`) — but a hand-edited file can hold a
    /// live project and a finished one under one name. `compute` keeps the
    /// later request on a clash, so the live ones go last: the live card is
    /// the one being worked on, and it must show its own numbers, measured to
    /// now against its own estimate, not a closed account's.
    func projectStats(now: Date = Date()) -> [String: ProjectStats] {
        let live = settings.categories.filter(\.isProject).map {
            ProjectStats.Request(name: $0.name,
                                 estimateHours: $0.project?.estimateHours,
                                 endingAt: now)
        }
        let finished = settings.finishedProjects.map {
            ProjectStats.Request(name: $0.name,
                                 estimateHours: $0.estimateHours,
                                 endingAt: $0.finishedOn)
        }
        return ProjectStats.compute(records: records, requests: finished + live,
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

    /// Whether a row can be finished right now: it is a project, and no
    /// focus session aimed at it is in flight.
    ///
    /// The second half is the one that needs saying. A session's record goes
    /// to whatever its target resolves to *when it ends*, and a name no
    /// longer in the list resolves to the bucket. Finishing mid-session would
    /// send that session's pomodoro there: the project would lose the last
    /// thing done on it and its card would be one short for good. Paused
    /// counts as in flight — the session is still owed a record. A session
    /// aimed anywhere else is no obstacle.
    func canFinishProject(id: UUID) -> Bool {
        guard let category = settings.categories.first(where: { $0.id == id }),
              category.isProject
        else { return false }
        guard phase == .work else { return true }
        return resolve(sessionTarget).map(Category.normalized)
            != Category.normalized(category.name)
    }

    /// Takes a project off the Focus tab and files its card. Returns false
    /// and changes nothing when `canFinishProject` says no.
    ///
    /// One assignment to `settings`, so one write. The row leaves as
    /// `removeCategory` removes one — its records keep their name, and a pin
    /// on it is cleared, because a pin left on a name that no longer resolves
    /// would silently pin the bucket.
    ///
    /// Unlike removal, a finish that takes the session target with it moves
    /// the target, in that same assignment. Finishing the project just worked
    /// on is the normal case, and a target name left behind read as the
    /// bucket: the Focus tab said "towards General", Start logged there, and
    /// `realignTarget()` never moved it — it only leaves a target whose goal
    /// is *met*, and the bucket's goal is usually 0 — until midnight or a
    /// hand pick, and never with auto-advance off. The stale name also made a
    /// later reopen silently the target again. So: with auto-advance on, aim
    /// where the start-of-day reset would, at `CategoryAdvance.topUnmet` over
    /// the rows that remain, else the bucket, stamped today as
    /// `restartFromTopOfRanking` stamps; with it off, the bucket, by name.
    /// No running-session check: `canFinishProject` already refused one aimed
    /// here. `removeCategory` keeps the old behaviour on purpose — changing
    /// an existing feature is its own decision — so the two differing is not
    /// an inconsistency to tidy away by deleting this.
    @discardableResult
    func finishProject(id: UUID, now: Date = Date()) -> Bool {
        guard canFinishProject(id: id),
              let category = settings.categories.first(where: { $0.id == id })
        else { return false }
        var updated = settings
        updated.categories.removeAll { $0.id == id }
        updated.finishedProjects.append(FinishedProject(
            name: category.name,
            estimateHours: category.project?.estimateHours,
            dailyGoal: category.dailyGoal,
            finishedOn: now))
        if updated.sessionTargetName.map(Category.normalized) == Category.normalized(category.name) {
            updated.targetPinned = false
            // Today's rows as they will be: the leaving row filtered out by
            // id, so it cannot hand the target back to itself.
            let remaining = todayProgress.filter { $0.id != category.id.uuidString }
            let next = settings.autoAdvanceTarget ? CategoryAdvance.topUnmet(in: remaining) : nil
            updated.aim(at: next ?? .fallback)
            // The wall clock, not `now`: `todayProgress`, which just chose this
            // target, reads wall-clock "today", and `pickTarget` and
            // `restartFromTopOfRanking` stamp the same way. Don't "fix" to `now`.
            updated.targetAimedOn = Date()
        }
        settings = updated
        return true
    }

    /// Puts a finished project back on the Focus tab with the goal and
    /// estimate it had, and drops its card. Its records were never touched,
    /// so they are simply its own again.
    ///
    /// At the **end** of the ranking: it has been out of the plan, and
    /// reappearing above today's priorities would re-aim the day on the
    /// strength of a click in History. The user can drag it up. The end is
    /// also below every one-time task, which keeps the tasks-on-top line
    /// (`TaskExpiry.moveKeepsTasksOnTop`) without having to look for it.
    ///
    /// The name guard cannot fail through the app — the name was reserved
    /// the whole time — but a hand-edited file can hold a live row with a
    /// finished project's name, and two rows with one name is the state
    /// every other path here refuses to create.
    @discardableResult
    func reopenProject(id: UUID) -> Bool {
        guard let entry = settings.finishedProjects.first(where: { $0.id == id }),
              !categoryExists(entry.name),
              Category.normalized(entry.name) != Category.normalized(settings.fallbackName)
        else { return false }
        var updated = settings
        updated.finishedProjects.removeAll { $0.id == id }
        updated.categories.append(Category(
            name: entry.name,
            dailyGoal: entry.dailyGoal,
            project: ProjectInfo(estimateHours: entry.estimateHours)))
        settings = updated
        return true
    }

    /// Drops a finished project's card. Its pomodoros stay in history under
    /// its name, which becomes an ordinary archived name again — free to be
    /// re-added, and reunited with them if it is.
    func removeFinishedProject(id: UUID) {
        guard settings.finishedProjects.contains(where: { $0.id == id }) else { return }
        settings.finishedProjects.removeAll { $0.id == id }
    }
}
