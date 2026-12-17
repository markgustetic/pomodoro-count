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
    /// that no longer resolves would silently pin the bucket. The target
    /// itself moves on to the top of what remains — Work, with its goal left.
    @Test func finishingThePinnedTargetClearsThePin() {
        let (m, _) = makeProjectModel()
        m.settings.sessionTargetName = "Thesis"
        m.settings.targetPinned = true
        #expect(m.finishProject(id: id("Thesis", in: m)))
        #expect(!m.settings.targetPinned)
        #expect(m.sessionTarget == .named("Work"))
    }

    // MARK: Where the target goes when its project is finished

    /// P (the target, a project), Q (a goal left), R (a goal left), the
    /// target aimed today, so nothing but the finish can move it.
    private func makeTargetModel(autoAdvance: Bool = true) -> (AppModel, URL) {
        let (m, url) = makeModel()
        var s = m.settings
        s.categoriesEnabled = true
        s.autoAdvanceTarget = autoAdvance
        s.categories = [
            Category(name: "P", dailyGoal: 2, project: ProjectInfo(estimateHours: 10)),
            Category(name: "Q", dailyGoal: 2),
            Category(name: "R", dailyGoal: 2),
        ]
        s.sessionTargetName = "P"
        s.targetAimedOn = Date()
        m.settings = s
        return (m, url)
    }

    /// Finishing the project being worked on is the normal case. Left on the
    /// finished name, the target read as the bucket, Start logged there, and
    /// the advance never moved it — it only leaves a target whose goal is met.
    @Test func finishingTheTargetAimsAtTheTopOfWhatRemains() {
        let (m, _) = makeTargetModel()
        #expect(m.finishProject(id: id("P", in: m)))
        #expect(m.sessionTarget == .named("Q"))
        #expect(m.settings.sessionTargetName == "Q")
        #expect(Calendar.current.isDateInToday(m.settings.targetAimedOn ?? .distantPast))

        m.startWork()
        m.forceCompleteForTesting()
        #expect(m.records.last?.category == "Q")
    }

    /// With every remaining goal met there is nothing to aim at, so the
    /// bucket — and the stale name goes, so a reopen cannot revive it.
    @Test func finishingTheTargetWithEveryGoalMetAimsAtTheBucket() {
        let (m, _) = makeTargetModel()
        m.records = (0..<2).flatMap { _ in
            ["Q", "R"].map { Record(at: Date(), source: "manual", category: $0, minutes: 50) }
        }
        #expect(m.finishProject(id: id("P", in: m)))
        #expect(m.sessionTarget == .fallback)
        #expect(m.settings.sessionTargetName == nil)
    }

    /// Auto-advance off: no ranking to follow, so the bucket, named as such.
    @Test func finishingTheTargetWithAutoAdvanceOffAimsAtTheBucket() {
        let (m, _) = makeTargetModel(autoAdvance: false)
        #expect(m.finishProject(id: id("P", in: m)))
        #expect(m.sessionTarget == .fallback)
        #expect(m.settings.sessionTargetName == nil)
        #expect(!m.settings.targetPinned)
    }

    @Test func finishingAProjectThatIsNotTheTargetLeavesTheTargetAlone() {
        let (m, _) = makeTargetModel()
        m.settings.sessionTargetName = "R"
        let stamp = m.settings.targetAimedOn
        #expect(m.finishProject(id: id("P", in: m)))
        #expect(m.settings.sessionTargetName == "R")
        #expect(m.sessionTarget == .named("R"))
        #expect(m.settings.targetAimedOn == stamp)
    }

    /// The stale name used to make a reopened project the target again, out
    /// from under whatever was aimed at in the meantime.
    @Test func reopeningAFinishedTargetDoesNotMakeItTheTargetAgain() {
        for autoAdvance in [true, false] {
            let (m, _) = makeTargetModel(autoAdvance: autoAdvance)
            #expect(m.finishProject(id: id("P", in: m)))
            #expect(m.reopenProject(id: m.settings.finishedProjects[0].id))
            #expect(m.sessionTarget != .named("P"))
            #expect(m.settings.sessionTargetName.map(Category.normalized) != "p")
        }
    }

    /// One assignment to `settings`: everything the finish changes is there
    /// together after the one call — the row gone, the card filed, the pin
    /// cleared, the target moved and stamped.
    @Test func finishingTheTargetChangesEverythingInOneStep() {
        let (m, _) = makeTargetModel()
        m.settings.targetPinned = true
        m.settings.targetAimedOn = .daysAgo(1)
        #expect(m.finishProject(id: id("P", in: m)))
        let s = m.settings
        #expect(s.categories.map(\.name) == ["Q", "R"])
        #expect(s.finishedProjects.map(\.name) == ["P"])
        #expect(!s.targetPinned)
        #expect(s.sessionTargetName == "Q")
        #expect(Calendar.current.isDateInToday(s.targetAimedOn ?? .distantPast))
    }

    // MARK: Finishing around a session

    /// Only a *focus* session aimed at the row is in flight. A break, armed
    /// or running, owes the project nothing.
    @Test func aBreakDoesNotBlockFinishing() {
        let (m, _) = makeTargetModel()
        m.settings.autoStartBreak = false
        m.startWork()
        m.forceCompleteForTesting()
        #expect(m.phase == .breakReady)
        #expect(m.canFinishProject(id: id("P", in: m)))
        m.startBreak()
        #expect(m.phase == .breakTime)
        #expect(m.canFinishProject(id: id("P", in: m)))
    }

    /// A running session re-aimed by hand belongs to its new target, so the
    /// old one can be finished and the record follows the re-aim.
    @Test func aRunningSessionReaimedElsewhereLetsTheOldTargetFinish() {
        let (m, _) = makeTargetModel()
        m.startWork()
        #expect(!m.canFinishProject(id: id("P", in: m)))
        m.selectTarget(.named("Q"))
        #expect(m.canFinishProject(id: id("P", in: m)))
        #expect(m.finishProject(id: id("P", in: m)))
        m.forceCompleteForTesting()
        #expect(m.records.last?.category == "Q")
    }

    /// Two rows with one name is the state every other path refuses to make,
    /// so only a hand-edited file holds these.
    @Test func reopeningIsRefusedWhenTheNameIsTaken() {
        let (m, _) = makeProjectModel()
        var s = m.settings
        s.finishedProjects = [
            FinishedProject(name: "work", estimateHours: nil, dailyGoal: 1, finishedOn: .daysAgo(3)),
            FinishedProject(name: " GENERAL ", estimateHours: nil, dailyGoal: 1, finishedOn: .daysAgo(3)),
        ]
        m.settings = s
        let before = m.settings
        #expect(!m.reopenProject(id: before.finishedProjects[0].id))
        #expect(!m.reopenProject(id: before.finishedProjects[1].id))
        #expect(m.settings.categories.map(\.name) == before.categories.map(\.name))
        #expect(m.settings.finishedProjects == before.finishedProjects)
    }

    /// Only a hand-edited file can hold a live project and a finished one
    /// under one name. The live card is the one on screen being worked on,
    /// so its numbers must be its own: measured to now, against its estimate.
    @Test func aLiveProjectWinsANameItSharesWithAFinishedOne() {
        let (m, _) = makeProjectModel()
        m.records.append(Record(at: Date(), source: "manual", category: "Thesis", minutes: 50))
        var s = m.settings
        s.finishedProjects = [FinishedProject(name: "thesis", estimateHours: 1, dailyGoal: 1,
                                              finishedOn: .daysAgo(30))]
        m.settings = s
        let stats = m.projectStats()["thesis"]
        #expect(stats?.minutesToday == 50)
        #expect(stats?.outlook != .reached(overMinutes: 90))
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

    /// The streak target is part of how the row was, like its goal.
    @Test func reopeningPutsTheStreakTargetBack() {
        let (m, _) = makeProjectModel()
        let thesis = id("Thesis", in: m)
        #expect(m.setProject(id: thesis, ProjectInfo(estimateHours: 80, streakDaysPerWeek: 3)))
        #expect(m.finishProject(id: thesis))
        #expect(m.settings.finishedProjects[0].streakDaysPerWeek == 3)
        #expect(m.reopenProject(id: m.settings.finishedProjects[0].id))
        #expect(m.settings.categories[1].project
                == ProjectInfo(estimateHours: 80, streakDaysPerWeek: 3))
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
