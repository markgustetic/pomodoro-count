import Testing
import Foundation
@testable import PomodoroCount

/// A project is a category that keeps score over its whole life. These cover
/// the kind itself; `ProjectStatsTests` covers the arithmetic.
@MainActor
@Suite struct ProjectTests {

    /// Categories on, two standing categories.
    private func makeCategorised() -> (AppModel, URL) {
        let (m, url) = makeModel()
        m.settings.categoriesEnabled = true
        m.settings.categories = [
            Category(name: "Work", dailyGoal: 4),
            Category(name: "Music", dailyGoal: 1),
        ]
        return (m, url)
    }

    // MARK: The kind

    @Test func aCategoryIsNotAProjectUnlessSaidSo() {
        #expect(!Category(name: "Work", dailyGoal: 4).isProject)
        #expect(Category(name: "Thesis", dailyGoal: 2, project: ProjectInfo()).isProject)
    }

    @Test func addingAProjectKeepsItsEstimate() {
        let (m, _) = makeCategorised()
        #expect(m.addCategory(name: " Thesis ", dailyGoal: 2,
                              project: ProjectInfo(estimateHours: 80)))
        let added = m.settings.categories.last
        #expect(added?.name == "Thesis")
        #expect(added?.dailyGoal == 2)
        #expect(added?.project == ProjectInfo(estimateHours: 80))
    }

    @Test func addingWithoutAProjectIsStillACategory() {
        let (m, _) = makeCategorised()
        #expect(m.addCategory(name: "Reading", dailyGoal: 1))
        #expect(m.settings.categories.last?.project == nil)
    }

    /// Below 1 is no estimate; above the cap is the cap.
    @Test func anEstimateOutOfRangeIsNormalised() {
        #expect(ProjectInfo(estimateHours: 0).normalized.estimateHours == nil)
        #expect(ProjectInfo(estimateHours: -5).normalized.estimateHours == nil)
        #expect(ProjectInfo(estimateHours: 20_000).normalized.estimateHours == 9999)
        #expect(ProjectInfo(estimateHours: 80).normalized.estimateHours == 80)
        #expect(ProjectInfo().normalized.estimateHours == nil)
    }

    // MARK: Converting

    @Test func aCategoryBecomesAProjectAndBack() {
        let (m, _) = makeCategorised()
        let id = m.settings.categories[0].id
        #expect(m.setProject(id: id, ProjectInfo(estimateHours: 120)))
        #expect(m.settings.categories[0].project?.estimateHours == 120)
        #expect(m.setProject(id: id, nil))
        #expect(m.settings.categories[0].project == nil)
    }

    /// Records follow the name, so converting costs nothing.
    @Test func convertingKeepsTheGoalTheOrderAndTheRecords() {
        let (m, _) = makeCategorised()
        m.records = [Record(at: .daysAgo(30), source: "manual", category: "Work"),
                     Record(at: Date(), source: "manual", category: "Work")]
        m.setProject(id: m.settings.categories[0].id, ProjectInfo())
        #expect(m.settings.categories.map(\.name) == ["Work", "Music"])
        #expect(m.settings.categories[0].dailyGoal == 4)
        #expect(m.records.count == 2)
        #expect(m.records.allSatisfy { $0.category == "Work" })
    }

    /// A task leaves tomorrow; it has no lifetime to keep score over.
    @Test func aTaskCannotBeAProject() {
        let (m, _) = makeCategorised()
        #expect(m.addTask(name: "Report", goal: 2))
        let task = m.settings.categories[0]
        #expect(!m.setProject(id: task.id, ProjectInfo()))
        #expect(m.settings.categories[0].project == nil)
    }

    @Test func settingAProjectOnAnUnknownRowChangesNothing() {
        let (m, _) = makeCategorised()
        #expect(!m.setProject(id: UUID(), ProjectInfo()))
        #expect(m.settings.categories.allSatisfy { !$0.isProject })
    }

    // MARK: Persistence

    /// A project with no estimate encodes as an empty object, and has to come
    /// back as a project rather than as nothing.
    @Test func aProjectSurvivesTheRoundTripWithAndWithoutAnEstimate() {
        let (m, url) = makeCategorised()
        m.setProject(id: m.settings.categories[0].id, ProjectInfo(estimateHours: 80))
        m.setProject(id: m.settings.categories[1].id, ProjectInfo())
        let reloaded = AppModel(storeURL: url).settings.categories
        #expect(reloaded[0].project == ProjectInfo(estimateHours: 80))
        #expect(reloaded[1].project == ProjectInfo())
        #expect(reloaded[1].isProject)
    }

    @Test func aFileWrittenBeforeProjectsLoadsWithNone() throws {
        let url = try storeURL(containing: """
        {"records":[],"settings":{"categoriesEnabled":true,"categories":[\
        {"id":"E0E4B0A0-0000-0000-0000-000000000001","name":"Work","dailyGoal":4}]}}
        """)
        let m = AppModel(storeURL: url)
        #expect(m.settings.categories.map(\.name) == ["Work"])
        #expect(m.settings.categories[0].project == nil)
    }

    // MARK: Progress rows

    @Test func todayProgressMarksProjects() {
        let (m, _) = makeCategorised()
        m.setProject(id: m.settings.categories[1].id, ProjectInfo())
        #expect(m.todayProgress.map(\.isProject) == [false, true, false])
    }

    @Test func aProjectRowSaysSoToVoiceOver() {
        let row = CategoryProgress(id: "x", name: "Thesis", done: 1, goal: 2,
                                   isFallback: false, isTarget: true, isProject: true)
        #expect(row.accessibilityValue == "1 of 2 pomodoros, session target, project")
        let goalless = CategoryProgress(id: "y", name: "Site", done: 3, goal: 0,
                                        isFallback: false, isTarget: false, isProject: true)
        #expect(goalless.accessibilityValue == "3 pomodoros, project")
    }
}
