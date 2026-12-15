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
