import Testing
import Foundation
@testable import PomodoroCount

/// Finishing takes a project off the Focus tab and keeps its card. The card
/// lives in its own list so that nothing which walks categories has to learn
/// to skip it.
@MainActor
@Suite struct ProjectFinishTests {

    /// Categories on: a project with a goal and an estimate, above a
    /// standing category, with two pomodoros already under the project.
    private func makeProjectModel() -> (AppModel, URL) {
        let (m, url) = makeModel()
        m.settings.categoriesEnabled = true
        m.settings.categories = [
            Category(name: "Thesis", dailyGoal: 2, project: ProjectInfo(estimateHours: 80)),
            Category(name: "Work", dailyGoal: 4),
        ]
        m.records = [Record(at: .daysAgo(40), source: "manual", category: "Thesis", minutes: 50),
                     Record(at: .daysAgo(35), source: "manual", category: "Thesis", minutes: 50)]
        return (m, url)
    }

    private func id(_ name: String, in m: AppModel) -> UUID {
        m.settings.categories.first { $0.name == name }!.id
    }

    // MARK: Finishing

    @Test func finishingMovesTheRowToTheFinishedListAndKeepsItsRecords() {
        let (m, _) = makeProjectModel()
        let when = Date.daysAgo(30)
        #expect(m.finishProject(id: id("Thesis", in: m), now: when))

        #expect(m.settings.categories.map(\.name) == ["Work"])
        #expect(m.settings.finishedProjects.count == 1)
        let entry = m.settings.finishedProjects[0]
        #expect(entry.name == "Thesis")
        #expect(entry.estimateHours == 80)
        #expect(entry.dailyGoal == 2)
        #expect(entry.finishedOn == when)
        #expect(m.records.count == 2)
        #expect(m.records.allSatisfy { $0.category == "Thesis" })
    }

    @Test func onlyAProjectCanBeFinished() {
        let (m, _) = makeProjectModel()
        #expect(!m.canFinishProject(id: id("Work", in: m)))
        #expect(!m.finishProject(id: id("Work", in: m)))
        #expect(!m.finishProject(id: UUID()))
        #expect(m.settings.categories.count == 2)
        #expect(m.settings.finishedProjects.isEmpty)
    }

    /// The session's record goes to whatever its target resolves to when it
    /// ends. Finish the project first and that is the bucket: the project
    /// would lose its last pomodoro and its card would be one short for good.
    @Test func finishIsRefusedWhileASessionAimedAtItIsInFlight() {
        let (m, _) = makeProjectModel()
        let thesis = id("Thesis", in: m)
        m.settings.sessionTargetName = "Thesis"
        m.startWork()
        #expect(!m.canFinishProject(id: thesis))
        #expect(!m.finishProject(id: thesis))

        // Paused is still in flight.
        m.pause()
        #expect(!m.canFinishProject(id: thesis))

        m.reset()
        #expect(m.canFinishProject(id: thesis))
        #expect(m.finishProject(id: thesis))
    }

    @Test func aSessionAimedElsewhereDoesNotBlockIt() {
        let (m, _) = makeProjectModel()
        m.settings.sessionTargetName = "Work"
        m.startWork()
        #expect(m.finishProject(id: id("Thesis", in: m)))
    }

    /// The same rule `removeCategory` keeps: a pin left standing on a name
    /// that no longer resolves would silently pin the bucket.
    @Test func finishingThePinnedTargetClearsThePin() {
        let (m, _) = makeProjectModel()
        m.settings.sessionTargetName = "Thesis"
        m.settings.targetPinned = true
        #expect(m.finishProject(id: id("Thesis", in: m)))
        #expect(!m.settings.targetPinned)
        #expect(m.sessionTarget == .fallback)
    }

    // MARK: The name stays reserved

    /// Otherwise a new "Thesis" would absorb the finished one's history and
    /// its card would keep growing.
    @Test func aFinishedNameCannotBeTakenByAnythingElse() {
        let (m, _) = makeProjectModel()
        #expect(m.finishProject(id: id("Thesis", in: m)))

        #expect(m.isFinishedProjectName("  THESIS "))
        #expect(!m.isCategoryNameAvailable("thesis"))
        #expect(!m.addCategory(name: "Thesis", dailyGoal: 1))
        #expect(!m.addTask(name: "Thesis", goal: 1))
        #expect(!m.renameCategory(id: id("Work", in: m), to: "Thesis"))
        #expect(!m.setFallbackName("Thesis"))
        #expect(m.settings.categories.map(\.name) == ["Work"])
    }

    /// A URL may not invent categories, and a finished project is not one.
    @Test func aLogAimedAtAFinishedProjectLandsInTheBucket() {
        let (m, _) = makeProjectModel()
        #expect(m.finishProject(id: id("Thesis", in: m)))
        m.handle(URL(string: "pomodorocount://log?category=Thesis")!)
        #expect(m.records.count == 3)
        #expect(m.records.last?.category == nil)
    }

    // MARK: Reopening and removing

    /// At the bottom: it has been out of the plan and does not get to jump
    /// the queue.
    @Test func reopeningPutsItBackAtTheBottomWithItsGoalAndEstimate() {
        let (m, _) = makeProjectModel()
        #expect(m.finishProject(id: id("Thesis", in: m)))
        let entry = m.settings.finishedProjects[0]

        #expect(m.reopenProject(id: entry.id))
        #expect(m.settings.finishedProjects.isEmpty)
        #expect(m.settings.categories.map(\.name) == ["Work", "Thesis"])
        #expect(m.settings.categories[1].dailyGoal == 2)
        #expect(m.settings.categories[1].project == ProjectInfo(estimateHours: 80))
        // Its records were never touched, so they are simply its own again.
        #expect(m.projectStats()["thesis"]?.pomodoros == 2)
    }

    @Test func reopeningSomethingThatIsNotThereChangesNothing() {
        let (m, _) = makeProjectModel()
        #expect(!m.reopenProject(id: UUID()))
        #expect(m.settings.categories.count == 2)
    }

    @Test func removingAFinishedEntryFreesTheNameAndKeepsTheRecords() {
        let (m, _) = makeProjectModel()
        #expect(m.finishProject(id: id("Thesis", in: m)))
        m.removeFinishedProject(id: m.settings.finishedProjects[0].id)

        #expect(m.settings.finishedProjects.isEmpty)
        #expect(m.records.count == 2)
        #expect(m.isCategoryNameAvailable("Thesis"))
    }

    // MARK: Stats and persistence

    @Test func aFinishedProjectIsMeasuredToTheDayItFinished() {
        let (m, _) = makeProjectModel()
        #expect(m.finishProject(id: id("Thesis", in: m), now: .daysAgo(30)))
        let stats = m.projectStats()["thesis"]
        #expect(stats?.pomodoros == 2)
        #expect(stats?.minutes == 100)
        #expect(stats?.minutesToday == 0)
        // Five days apart, so its trend is a week or two long, not the six
        // it would be if it ran on to today.
        #expect((stats?.weeks.count ?? 0) <= 3)
    }

    /// The Projects view has to stay reachable when every project is done.
    @Test func hasProjectsCountsFinishedOnes() {
        let (m, _) = makeProjectModel()
        #expect(m.finishProject(id: id("Thesis", in: m)))
        #expect(!m.settings.categories.contains { $0.isProject })
        #expect(m.hasProjects)
    }

    /// Finished at a whole second: the store writes ISO 8601 without
    /// fractions, so a `Date()` with them would come back a few hundred
    /// milliseconds different — a fact about the date format, not about
    /// this list (`PersistenceTests` uses whole seconds for the same reason).
    @Test func finishedProjectsSurviveTheRoundTrip() {
        let (m, url) = makeProjectModel()
        #expect(m.finishProject(id: id("Thesis", in: m),
                                now: Date(timeIntervalSince1970: 1_800_000_000)))
        let reloaded = AppModel(storeURL: url)
        #expect(reloaded.settings.finishedProjects == m.settings.finishedProjects)
    }

    @Test func aFileWrittenBeforeFinishedProjectsLoadsWithNone() throws {
        let url = try storeURL(containing: """
        {"records":[],"settings":{"categoriesEnabled":true}}
        """)
        #expect(AppModel(storeURL: url).settings.finishedProjects.isEmpty)
    }

    // MARK: Decoding what is on disk

    /// The estimate goes through the one rule `ProjectInfo` keeps: below the
    /// range is no estimate, above it is the cap. A hand-edited `Int.max`
    /// would otherwise trap the first time hours are multiplied by 60.
    @Test func aStoredEstimateOutOfRangeIsClampedOnLoad() throws {
        let url = try storeURL(containing: """
        {"records":[],"settings":{"categoriesEnabled":true,"finishedProjects":[
          {"id":"0B4C1C3A-6C55-4A3E-9E2E-6A1E5B0F1A01","name":"Zero","estimateHours":0,
           "dailyGoal":1,"finishedOn":"2026-06-08T12:00:00Z"},
          {"id":"0B4C1C3A-6C55-4A3E-9E2E-6A1E5B0F1A02","name":"Max","estimateHours":9223372036854775807,
           "dailyGoal":1,"finishedOn":"2026-06-08T12:00:00Z"}]}}
        """)
        let finished = AppModel(storeURL: url).settings.finishedProjects
        #expect(finished.map(\.name) == ["Zero", "Max"])
        #expect(finished[0].estimateHours == nil)
        #expect(finished[1].estimateHours == 9999)
    }

    /// Exactly the shape `Tools/seed-projects.py` writes — upper-case UUID,
    /// whole-second ISO 8601 with a Z — so a render of the seeded store
    /// loads it rather than backing the file up as unreadable.
    @Test func theSeedScriptsShapeLoads() throws {
        let url = try storeURL(containing: """
        {"records":[],"settings":{"categoriesEnabled":true,"finishedProjects":[
          {"id":"6F1D3C1E-2B7A-4C59-9A3B-1E2D3C4B5A69","name":"Tax return",
           "estimateHours":5,"dailyGoal":1,"finishedOn":"2026-06-08T09:41:07Z"}]}}
        """)
        let m = AppModel(storeURL: url)
        #expect(m.settings.finishedProjects.count == 1)
        let entry = m.settings.finishedProjects[0]
        #expect(entry.name == "Tax return")
        #expect(entry.estimateHours == 5)
        #expect(entry.dailyGoal == 1)
        #expect(entry.finishedOn == ISO8601DateFormatter().date(from: "2026-06-08T09:41:07Z"))
    }

    /// A missing id or goal must not make the whole store unreadable: the
    /// id is only for SwiftUI, and a goal of 1 is what a new row gets.
    @Test func aFinishedEntryMissingItsIdOrGoalStillLoads() throws {
        let url = try storeURL(containing: """
        {"records":[],"settings":{"finishedProjects":[
          {"name":"Bare","finishedOn":"2026-06-08T12:00:00Z"}]}}
        """)
        let finished = AppModel(storeURL: url).settings.finishedProjects
        #expect(finished.count == 1)
        #expect(finished.first?.dailyGoal == 1)
        #expect(finished.first?.estimateHours == nil)
    }

    // MARK: Where a finished project still shows

    /// With every project finished, History still offers Projects — the
    /// pure rule in `HistoryTab.Grouping` reads `hasProjects`.
    @Test func onlyFinishedProjectsStillOfferTheProjectsView() {
        let (m, _) = makeProjectModel()
        #expect(m.finishProject(id: id("Thesis", in: m)))
        #expect(HistoryTab.Grouping.offered(categoriesEnabled: m.settings.categoriesEnabled,
                                            hasProjects: m.hasProjects)
                .contains(.projects))
    }

    /// Reopening appends below everything, which with a one-time task
    /// present is below the task too — the legal side of the task line.
    @Test func reopeningWithATaskPresentKeepsTheTaskFirst() {
        let (m, _) = makeProjectModel()
        #expect(m.finishProject(id: id("Thesis", in: m)))
        #expect(m.addTask(name: "Call the bank", goal: 1))
        #expect(m.settings.categories.first?.isTask == true)

        #expect(m.reopenProject(id: m.settings.finishedProjects[0].id))
        #expect(m.settings.categories.map(\.name) == ["Call the bank", "Work", "Thesis"])
        #expect(m.settings.categories.first?.isTask == true)
        #expect(m.settings.categories.last?.isProject == true)
    }

    /// A finished project's records keep its name, so "By category" lists
    /// it as it lists any archived name, with its count.
    @Test func byCategoryStillCountsAFinishedProjectsPomodoros() {
        let (m, _) = makeProjectModel()
        #expect(m.finishProject(id: id("Thesis", in: m)))
        let thesis = m.categoryTotals(days: 365).first { $0.name == "Thesis" }
        #expect(thesis?.count == 2)
        #expect(m.csvExport().components(separatedBy: "\n").filter { $0.contains(",Thesis,") }.count == 2)
    }
}
