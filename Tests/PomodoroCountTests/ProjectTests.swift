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

    /// Zero hours in the popover's field never reaches here (the parser
    /// refuses it), but a value that arrives some other way is normalised to
    /// a project with nothing to measure against, not stored as zero.
    @Test func aZeroEstimateIsStoredAsAProjectWithNoEstimate() {
        let (m, _) = makeCategorised()
        #expect(m.setProject(id: m.settings.categories[0].id, ProjectInfo(estimateHours: 0)))
        #expect(m.settings.categories[0].project == ProjectInfo())
    }

    /// "Not a project" asked of a row that already isn't one is a success
    /// that changes nothing, so the popover's Done can't fail on it.
    @Test func turningOffAProjectThatIsNotOneChangesNothing() {
        let (m, _) = makeCategorised()
        let before = m.settings.categories
        #expect(m.setProject(id: before[1].id, nil))
        #expect(m.settings.categories == before)
    }

    /// Renaming rewrites the row's name and its records; the project rides
    /// along with the row, or a rename would silently end the project.
    @Test func renamingAProjectKeepsItAProject() {
        let (m, _) = makeCategorised()
        let id = m.settings.categories[0].id
        m.setProject(id: id, ProjectInfo(estimateHours: 80))
        #expect(m.renameCategory(id: id, to: "Thesis"))
        #expect(m.settings.categories[0].name == "Thesis")
        #expect(m.settings.categories[0].project == ProjectInfo(estimateHours: 80))
    }

    /// Every mutation of `settings` is a save, so an unchanged value must not
    /// mutate. Checked by removing the file: a save would put it back, and
    /// unlike a modification date that needs no clock resolution to trust.
    @Test func settingTheSameProjectAgainDoesNotWriteTheStore() throws {
        let (m, url) = makeCategorised()
        let id = m.settings.categories[0].id
        m.setProject(id: id, ProjectInfo(estimateHours: 80))
        #expect(FileManager.default.fileExists(atPath: url.path))
        try FileManager.default.removeItem(at: url)
        #expect(m.setProject(id: id, ProjectInfo(estimateHours: 80)))
        #expect(!FileManager.default.fileExists(atPath: url.path))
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

    /// A store written by hand, or damaged, may hold an estimate the form
    /// would never have let through. It loads clamped, by the same rule
    /// `normalized` applies, rather than as-is: later arithmetic multiplies
    /// hours by 60, and an `Int.max` there traps.
    @Test func aStoredEstimateOutOfRangeLoadsClamped() throws {
        func loaded(_ project: String) throws -> ProjectInfo? {
            let url = try storeURL(containing: """
            {"records":[],"settings":{"categoriesEnabled":true,"categories":[\
            {"id":"E0E4B0A0-0000-0000-0000-000000000001","name":"Work","dailyGoal":4,\
            "project":\(project)}]}}
            """)
            return AppModel(storeURL: url).settings.categories.first?.project
        }
        #expect(try loaded(#"{"estimateHours":0}"#) == ProjectInfo())
        #expect(try loaded(#"{"estimateHours":-5}"#) == ProjectInfo())
        #expect(try loaded(#"{"estimateHours":9223372036854775807}"#)
                == ProjectInfo(estimateHours: 9999))
        #expect(try loaded("{}") == ProjectInfo())
        #expect(try loaded(#"{"estimateHours":80}"#) == ProjectInfo(estimateHours: 80))
    }

    // MARK: The streak target

    /// Days a week, 1 to 6: seven a week is what "every day" already is.
    /// Below the range is no weekly target at all; above it is the cap.
    @Test func aStreakTargetIsClampedTheWayAnEstimateIs() {
        #expect(ProjectInfo().streakDaysPerWeek == nil)
        #expect(ProjectInfo(streakDaysPerWeek: 3).normalized.streakDaysPerWeek == 3)
        #expect(ProjectInfo(streakDaysPerWeek: 0).normalized.streakDaysPerWeek == nil)
        #expect(ProjectInfo(streakDaysPerWeek: -2).normalized.streakDaysPerWeek == nil)
        #expect(ProjectInfo(streakDaysPerWeek: 7).normalized.streakDaysPerWeek == 6)
        #expect(ProjectInfo(estimateHours: 80, streakDaysPerWeek: 3).normalized
                == ProjectInfo(estimateHours: 80, streakDaysPerWeek: 3))
    }

    /// A store from before the setting has no key, and that is a daily
    /// streak; a damaged one loads clamped rather than as-is.
    @Test func aStoredStreakTargetLoadsClamped() throws {
        func loaded(_ project: String) throws -> ProjectInfo? {
            let url = try storeURL(containing: """
            {"records":[],"settings":{"categoriesEnabled":true,"categories":[\
            {"id":"E0E4B0A0-0000-0000-0000-000000000001","name":"Work","dailyGoal":4,\
            "project":\(project)}]}}
            """)
            return AppModel(storeURL: url).settings.categories.first?.project
        }
        #expect(try loaded(#"{"estimateHours":80}"#)?.streakDaysPerWeek == nil)
        #expect(try loaded(#"{"streakDaysPerWeek":3}"#) == ProjectInfo(streakDaysPerWeek: 3))
        #expect(try loaded(#"{"streakDaysPerWeek":0}"#) == ProjectInfo())
        #expect(try loaded(#"{"streakDaysPerWeek":9223372036854775807}"#)
                == ProjectInfo(streakDaysPerWeek: 6))
    }

    @Test func theStreakTargetSurvivesASaveAndALoad() {
        let (m, url) = makeCategorised()
        let id = m.settings.categories[0].id
        #expect(m.setProject(id: id, ProjectInfo(estimateHours: 80, streakDaysPerWeek: 4)))
        #expect(AppModel(storeURL: url).settings.categories[0].project
                == ProjectInfo(estimateHours: 80, streakDaysPerWeek: 4))
        // Changing only the target is a change.
        #expect(m.setProject(id: id, ProjectInfo(estimateHours: 80)))
        #expect(m.settings.categories[0].project?.streakDaysPerWeek == nil)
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

    // MARK: The lifetime count on the row

    /// Today's count and the lifetime one are different numbers, and only a
    /// project carries the second. The old records are spelled differently
    /// on purpose: a name is matched the way every other tally matches it.
    @Test func aProjectRowCarriesEveryPomodoroItEverHad() {
        let (m, _) = makeCategorised()
        m.setProject(id: m.settings.categories[0].id, ProjectInfo())
        let longAgo = Date().addingTimeInterval(-40 * 86_400)
        m.records = [Record(at: longAgo, source: "manual", category: "WORK"),
                     Record(at: longAgo, source: "manual", category: " work"),
                     Record(at: longAgo, source: "manual", category: "Work"),
                     Record(at: longAgo, source: "manual", category: "Music"),
                     Record(at: longAgo, source: "manual"),
                     Record(at: Date(), source: "manual", category: "Work"),
                     Record(at: Date(), source: "manual", category: "Work")]
        let rows = m.todayProgress
        #expect(rows.map(\.done) == [2, 0, 0])
        #expect(rows.map(\.lifetime) == [5, nil, nil])
    }

    /// The row and the card in History must not disagree about one project.
    @Test func theRowCountsWhatTheCardCounts() {
        let (m, _) = makeCategorised()
        m.setProject(id: m.settings.categories[0].id, ProjectInfo(estimateHours: 10))
        let longAgo = Date().addingTimeInterval(-200 * 86_400)
        m.records = Array(repeating: Record(at: longAgo, source: "manual", category: "Work"),
                          count: 7)
            + [Record(at: Date(), source: "timer", category: "work", minutes: 12)]
        #expect(m.todayProgress[0].lifetime == 8)
        #expect(m.todayProgress[0].lifetime == m.projectStats()["work"]?.pomodoros)
    }

    /// Zero, not nothing: a project that hasn't started still says where it
    /// stands, and the row doesn't change shape on its first pomodoro.
    @Test func aProjectNotYetStartedCountsZero() {
        let (m, _) = makeCategorised()
        m.setProject(id: m.settings.categories[1].id, ProjectInfo())
        #expect(m.todayProgress.map(\.lifetime) == [nil, 0, nil])
    }

    @Test func theLifetimeCountReadsAsATotal() {
        func row(_ lifetime: Int?) -> CategoryProgress {
            CategoryProgress(id: "x", name: "Thesis", done: 1, goal: 2, isFallback: false,
                             isTarget: true, isProject: lifetime != nil, lifetime: lifetime)
        }
        #expect(row(38).lifetimeText == "38 total")
        #expect(row(1).lifetimeText == "1 total")
        #expect(row(0).lifetimeText == "0 total")
        #expect(row(nil).lifetimeText == nil)
        #expect(row(38).accessibilityValue
                == "1 of 2 pomodoros, session target, project, 38 in total")
        #expect(row(nil).accessibilityValue == "1 of 2 pomodoros, session target")
    }

    // MARK: The streak on the row

    /// Noon `daysAgo` days ago — noon so nothing nudges it across midnight.
    private func noon(daysAgo: Int) -> Date {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: -daysAgo, to: cal.startOfDay(for: Date()))!
        return cal.date(byAdding: .hour, value: 12, to: day)!
    }

    /// A project's streak is its own: days in a row with a pomodoro *for
    /// it*. The header's flame counts any pomodoro, so a day spent on Music
    /// keeps that one alive and must not keep this one.
    @Test func aProjectRowCarriesItsOwnStreak() {
        let (m, _) = makeCategorised()
        m.setProject(id: m.settings.categories[0].id, ProjectInfo())
        m.records = [Record(at: noon(daysAgo: 3), source: "manual", category: "Music"),
                     Record(at: noon(daysAgo: 2), source: "manual", category: "WORK"),
                     Record(at: noon(daysAgo: 1), source: "manual", category: " work"),
                     Record(at: noon(daysAgo: 1), source: "manual", category: "Work"),
                     Record(at: noon(daysAgo: 0), source: "manual", category: "Work")]
        #expect(m.todayProgress.map(\.streak) == [3, nil, nil])
        #expect(m.streakDays == 4)
    }

    @Test func aDayOnSomethingElseBreaksTheProjectsStreak() {
        let (m, _) = makeCategorised()
        m.setProject(id: m.settings.categories[0].id, ProjectInfo())
        m.records = [Record(at: noon(daysAgo: 2), source: "manual", category: "Work"),
                     Record(at: noon(daysAgo: 1), source: "manual", category: "Music"),
                     Record(at: noon(daysAgo: 0), source: "manual", category: "Work")]
        #expect(m.todayProgress[0].streak == 1)
    }

    /// The header's rule, for the header's reason: nothing yet today is a
    /// streak that hasn't grown, not one that broke at midnight.
    @Test func anOpenTodayKeepsTheProjectsStreakAlive() {
        let (m, _) = makeCategorised()
        m.setProject(id: m.settings.categories[0].id, ProjectInfo())
        m.records = [Record(at: noon(daysAgo: 2), source: "manual", category: "Work"),
                     Record(at: noon(daysAgo: 1), source: "manual", category: "Work")]
        #expect(m.todayProgress[0].streak == 2)
        m.records = [Record(at: noon(daysAgo: 3), source: "manual", category: "Work"),
                     Record(at: noon(daysAgo: 2), source: "manual", category: "Work")]
        #expect(m.todayProgress[0].streak == 0)
    }

    /// The order records sit in is not the order they happened in: a session
    /// that ran out during a sleep is stamped earlier than a log made on
    /// wake. The streak must not depend on it.
    @Test func theStreakDoesNotDependOnRecordOrder() {
        let (m, _) = makeCategorised()
        m.setProject(id: m.settings.categories[0].id, ProjectInfo())
        m.records = [0, 3, 1, 5, 2, 1, 0].map {
            Record(at: noon(daysAgo: $0), source: "manual", category: "Work")
        }
        #expect(m.todayProgress[0].streak == 4)
    }

    @Test func aProjectNotYetStartedHasNoStreak() {
        let (m, _) = makeCategorised()
        m.setProject(id: m.settings.categories[1].id, ProjectInfo())
        #expect(m.todayProgress.map(\.streak) == [nil, 0, nil])
    }

    /// Noon on day `day` (0 = the week's first) of the week `weeksAgo`
    /// weeks before this one, by the calendar the app reads.
    private func noon(weeksAgo: Int, day: Int) -> Date {
        let cal = Calendar.current
        var week = cal.dateInterval(of: .weekOfYear, for: Date())!
        for _ in 0..<weeksAgo {
            week = cal.dateInterval(of: .weekOfYear, for: week.start.addingTimeInterval(-1))!
        }
        let start = cal.date(byAdding: .day, value: day, to: week.start)!
        return cal.date(byAdding: .hour, value: 12, to: cal.startOfDay(for: start))!
    }

    /// A project with a weekly target counts weeks, and says so. The same
    /// records under a daily streak are no run at all: two days a week is
    /// never two days running here.
    @Test func aWeeklyTargetCountsWeeksOnTheRow() {
        let (m, _) = makeCategorised()
        let id = m.settings.categories[0].id
        m.records = [1, 2, 3].flatMap { week in
            [0, 3].map { Record(at: noon(weeksAgo: week, day: $0), source: "manual", category: "Work") }
        } + [Record(at: noon(weeksAgo: 3, day: 5), source: "manual", category: "Music")]

        m.setProject(id: id, ProjectInfo(streakDaysPerWeek: 2))
        #expect(m.todayProgress.map(\.streak) == [3, nil, nil])
        #expect(m.todayProgress.map(\.streakPerWeek) == [2, nil, nil])

        // Three days a week was never met.
        m.setProject(id: id, ProjectInfo(streakDaysPerWeek: 3))
        #expect(m.todayProgress[0].streak == 0)

        m.setProject(id: id, ProjectInfo())
        #expect(m.todayProgress[0].streakPerWeek == nil)
        #expect((m.todayProgress[0].streak ?? 9) <= 1)
    }

    @Test func aWeeklyStreakReadsInWeeks() {
        func row(_ streak: Int, perWeek: Int?) -> CategoryProgress {
            CategoryProgress(id: "x", name: "Thesis", done: 1, goal: 2, isFallback: false,
                             isTarget: false, isProject: true, lifetime: 38,
                             streak: streak, streakPerWeek: perWeek)
        }
        #expect(row(14, perWeek: nil).streakText == "14")
        #expect(row(6, perWeek: 3).streakText == "6 wk")
        #expect(row(1, perWeek: 3).streakText == nil, "one week is not a run either")
        #expect(row(0, perWeek: nil).streakText == nil)
        #expect(row(6, perWeek: 3).accessibilityValue
                == "1 of 2 pomodoros, project, 38 in total, 6 week streak at 3 days a week")
        #expect(row(6, perWeek: 1).accessibilityValue
                == "1 of 2 pomodoros, project, 38 in total, 6 week streak at 1 day a week")
    }

    /// One day is today, not a run — the rule the header's flame follows.
    @Test func theStreakIsShownOnlyOnceItIsARun() {
        func row(_ streak: Int?) -> CategoryProgress {
            CategoryProgress(id: "x", name: "Thesis", done: 1, goal: 2, isFallback: false,
                             isTarget: false, isProject: true, lifetime: 38, streak: streak)
        }
        #expect(row(nil).streakRun == nil)
        #expect(row(0).streakRun == nil)
        #expect(row(1).streakRun == nil)
        #expect(row(2).streakRun == 2)
        #expect(row(14).streakRun == 14)
        #expect(row(14).accessibilityValue
                == "1 of 2 pomodoros, project, 38 in total, 14 day streak")
        #expect(row(1).accessibilityValue == "1 of 2 pomodoros, project, 38 in total")
    }

    // MARK: Stats

    @Test func hasProjectsOnlyOnceThereIsOne() {
        let (m, _) = makeCategorised()
        #expect(!m.hasProjects)
        m.setProject(id: m.settings.categories[0].id, ProjectInfo())
        #expect(m.hasProjects)
    }

    @Test func projectStatsCoversEveryLiveProjectAndNothingElse() {
        let (m, _) = makeCategorised()
        m.setProject(id: m.settings.categories[0].id, ProjectInfo())
        m.records = [Record(at: Date(), source: "manual", category: "Work", minutes: 30),
                     Record(at: Date(), source: "manual", category: "Music", minutes: 30)]
        let stats = m.projectStats()
        #expect(Array(stats.keys) == ["work"])
        #expect(stats["work"]?.minutes == 30)
    }

    /// Old records are priced at the Focus setting as it is now.
    @Test func recordsWithNoLengthArePricedAtTheCurrentFocusLength() {
        let (m, _) = makeCategorised()
        m.setProject(id: m.settings.categories[0].id, ProjectInfo())
        m.records = [Record(at: Date(), source: "manual", category: "Work")]
        m.settings.workMinutes = 25
        #expect(m.projectStats()["work"]?.minutes == 25)
        m.settings.workMinutes = 50
        #expect(m.projectStats()["work"]?.minutes == 50)
    }

    @Test func theLifetimeLineIsForProjectsOnly() {
        let (m, _) = makeCategorised()
        let work = m.settings.categories[0]
        let music = m.settings.categories[1]
        m.setProject(id: work.id, ProjectInfo(estimateHours: 80))
        m.records = Array(repeating: Record(at: Date(), source: "manual",
                                            category: "Work", minutes: 90), count: 3)
        #expect(m.lifetimeLine(forRowID: work.id.uuidString) == "4.5 h of 80 h")
        #expect(m.lifetimeLine(forRowID: music.id.uuidString) == nil)
        #expect(m.lifetimeLine(forRowID: "fallback") == nil)
    }
}
