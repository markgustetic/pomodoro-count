import Testing
@testable import PomodoroCount

@Suite struct ProjectEstimateTests {

    @Test func anEmptyFieldIsNoEstimate() {
        #expect(ProjectEstimate.parse("") == .empty)
        #expect(ProjectEstimate.parse("   ") == .empty)
    }

    @Test func wholeHoursInRangeAreAccepted() {
        #expect(ProjectEstimate.parse("1") == .hours(1))
        #expect(ProjectEstimate.parse(" 80 ") == .hours(80))
        #expect(ProjectEstimate.parse("9999") == .hours(9999))
    }

    @Test func anythingElseIsInvalid() {
        #expect(ProjectEstimate.parse("0") == .invalid)
        #expect(ProjectEstimate.parse("-3") == .invalid)
        #expect(ProjectEstimate.parse("10000") == .invalid)
        #expect(ProjectEstimate.parse("4.5") == .invalid)
        #expect(ProjectEstimate.parse("abc") == .invalid)
        #expect(ProjectEstimate.parse("80h") == .invalid)
    }

    @Test func valueIsTheHoursOrNothing() {
        #expect(ProjectEstimate.hours(80).value == 80)
        #expect(ProjectEstimate.empty.value == nil)
        #expect(ProjectEstimate.invalid.value == nil)
    }
}

/// Whether the options popover holds an edit Done has not saved. Finish acts
/// on the stored values, so it waits while this is true rather than silently
/// dropping what was typed.
@Suite struct ProjectDraftTests {

    private let eighty = ProjectInfo(estimateHours: 80)
    private let bare = ProjectInfo(estimateHours: nil)

    @Test func whatThePopoverOpenedWithIsClean() {
        #expect(!ProjectDraft.isDirty(openedWith: eighty, tracking: true, estimateText: "80", streakDaysPerWeek: nil))
        #expect(!ProjectDraft.isDirty(openedWith: bare, tracking: true, estimateText: "", streakDaysPerWeek: nil))
        #expect(!ProjectDraft.isDirty(openedWith: nil, tracking: false, estimateText: "", streakDaysPerWeek: nil))
    }

    /// Compared parsed, not as text: " 80 " is the same estimate.
    @Test func whitespaceAroundTheSameEstimateIsClean() {
        #expect(!ProjectDraft.isDirty(openedWith: eighty, tracking: true, estimateText: " 80 ", streakDaysPerWeek: nil))
        #expect(!ProjectDraft.isDirty(openedWith: bare, tracking: true, estimateText: "   ", streakDaysPerWeek: nil))
    }

    @Test func aNewEstimateIsDirty() {
        #expect(ProjectDraft.isDirty(openedWith: eighty, tracking: true, estimateText: "120", streakDaysPerWeek: nil))
        #expect(ProjectDraft.isDirty(openedWith: eighty, tracking: true, estimateText: "", streakDaysPerWeek: nil))
        #expect(ProjectDraft.isDirty(openedWith: bare, tracking: true, estimateText: "5", streakDaysPerWeek: nil))
    }

    /// Half-typed nonsense is still an edit in progress.
    @Test func anInvalidEstimateIsDirty() {
        #expect(ProjectDraft.isDirty(openedWith: eighty, tracking: true, estimateText: "8o", streakDaysPerWeek: nil))
        #expect(ProjectDraft.isDirty(openedWith: bare, tracking: true, estimateText: "0", streakDaysPerWeek: nil))
    }

    @Test func flippingTheToggleIsDirty() {
        #expect(ProjectDraft.isDirty(openedWith: eighty, tracking: false, estimateText: "80", streakDaysPerWeek: nil))
        #expect(ProjectDraft.isDirty(openedWith: nil, tracking: true, estimateText: "", streakDaysPerWeek: nil))
    }

    /// Unticked, the field is hidden and Done ignores it, so what it holds
    /// is no edit.
    @Test func theFieldDoesNotCountWhileUntracked() {
        #expect(!ProjectDraft.isDirty(openedWith: nil, tracking: false, estimateText: "40", streakDaysPerWeek: nil))
    }

    /// The streak target is part of the draft like the estimate is.
    @Test func aNewStreakTargetIsDirty() {
        let weekly = ProjectInfo(estimateHours: 80, streakDaysPerWeek: 3)
        #expect(ProjectDraft.isDirty(openedWith: eighty, tracking: true, estimateText: "80",
                                     streakDaysPerWeek: 3))
        #expect(ProjectDraft.isDirty(openedWith: weekly, tracking: true, estimateText: "80",
                                     streakDaysPerWeek: nil))
        #expect(ProjectDraft.isDirty(openedWith: weekly, tracking: true, estimateText: "80",
                                     streakDaysPerWeek: 4))
        #expect(!ProjectDraft.isDirty(openedWith: weekly, tracking: true, estimateText: "80",
                                      streakDaysPerWeek: 3))
        #expect(!ProjectDraft.isDirty(openedWith: nil, tracking: false, estimateText: "",
                                      streakDaysPerWeek: 3))
    }
}
