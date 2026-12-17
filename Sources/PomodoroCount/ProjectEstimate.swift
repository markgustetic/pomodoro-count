import Foundation

/// What the text in an estimate field means.
///
/// Three answers, not two, because the field is optional: empty is a
/// perfectly good project with nothing to measure against, and that must not
/// be confused with text the form should refuse. Pure and here so the two
/// forms that have the field (`AddCategoryForm`, `ProjectOptionsPopover`)
/// share one reading of it, and so the edges are tested.
enum ProjectEstimate: Equatable {
    /// Nothing typed: a project without an estimate.
    ///
    /// Not called `none`: the moment a value of this type is optional,
    /// `== .none` resolves to `Optional.none` and silently means "is nil".
    case empty
    /// Whole hours within `ProjectInfo.estimateRange`.
    case hours(Int)
    /// Something typed that isn't that. The form disables its button and
    /// says why.
    case invalid

    static func parse(_ text: String) -> ProjectEstimate {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard let value = Int(trimmed), ProjectInfo.estimateRange.contains(value)
        else { return .invalid }
        return .hours(value)
    }

    /// The hours to store, or nil for both "empty" and "invalid" — a caller
    /// that must tell those apart compares against `.invalid` first.
    var value: Int? {
        if case .hours(let hours) = self { return hours }
        return nil
    }
}

/// Whether `ProjectOptionsPopover` holds an edit that Done has not saved.
///
/// The popover's "Finish project" acts at once, on the *stored* values, so a
/// new estimate typed and then Finish pressed was silently dropped. Finish
/// waits while this is true instead of applying the draft first: that would
/// be a second write, mixing an edit and an ending into one press.
///
/// Compared parsed, not as text — " 80 " is the estimate the popover opened
/// with — and an unparseable field is an edit in progress, so dirty. While
/// untracked the field is hidden and Done ignores it, so its text is no edit.
/// The streak target is part of the draft on the same terms.
enum ProjectDraft {
    static func isDirty(openedWith: ProjectInfo?, tracking: Bool, estimateText: String,
                        streakDaysPerWeek: Int?) -> Bool {
        guard tracking == (openedWith != nil) else { return true }
        guard tracking, let openedWith else { return false }
        guard streakDaysPerWeek == openedWith.streakDaysPerWeek else { return true }
        let draft = ProjectEstimate.parse(estimateText)
        return draft == .invalid || draft.value != openedWith.estimateHours
    }
}
