import SwiftUI

/// What a Settings row's "…" opens: whether the row is a project, its
/// estimate, and the streak it keeps.
///
/// A popover for the reason every dialog in this panel is one — an alert or a
/// sheet takes key status from the menu bar panel, which dismisses when it
/// loses it. And closures rather than the model, because popover content is
/// its own window where `@EnvironmentObject` does not reliably reach.
///
/// The toggle and the field are a **draft**. Nothing is written until Done:
/// each mutation of `settings` is a save, and typing "120" would otherwise be
/// three of them — and Esc should be able to mean "never mind".
struct ProjectOptionsPopover: View {
    let name: String
    @Binding var isPresented: Bool
    /// nil turns the row back into a category.
    let apply: (ProjectInfo?) -> Void
    /// Present for a row that is already a project. nil hides the control.
    let onFinish: (() -> Void)?
    /// False while a session aimed at this project is in flight — see
    /// `AppModel.canFinishProject`.
    let canFinish: Bool

    /// Whether the row came in with an estimate, so the unticked caption
    /// can say that Done forgets it.
    private let hadEstimate: Bool
    /// What the popover opened with, so Finish can tell an unsaved draft.
    private let openedWith: ProjectInfo?

    @State private var tracking: Bool
    @State private var estimateText: String
    /// nil is a streak counted every day; see `StreakTargetPicker`.
    @State private var streakDaysPerWeek: Int?
    @Environment(\.palette) private var palette

    init(name: String, project: ProjectInfo?, isPresented: Binding<Bool>,
         canFinish: Bool = true, onFinish: (() -> Void)? = nil,
         apply: @escaping (ProjectInfo?) -> Void) {
        self.name = name
        self._isPresented = isPresented
        self.apply = apply
        self.onFinish = onFinish
        self.canFinish = canFinish
        self.hadEstimate = project?.estimateHours != nil
        self.openedWith = project
        _tracking = State(initialValue: project != nil)
        _estimateText = State(initialValue: project?.estimateHours.map(String.init) ?? "")
        _streakDaysPerWeek = State(initialValue: project?.streakDaysPerWeek)
    }

    private var estimate: ProjectEstimate { ProjectEstimate.parse(estimateText) }
    private var canSave: Bool { !tracking || estimate != .invalid }
    private var hasUnsavedDraft: Bool {
        ProjectDraft.isDirty(openedWith: openedWith, tracking: tracking,
                             estimateText: estimateText, streakDaysPerWeek: streakDaysPerWeek)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)

            Toggle("Track as a project", isOn: $tracking)

            if tracking {
                TextField("Hours estimate (optional)", text: $estimateText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)
                    .accessibilityLabel("Estimate in hours, optional")

                if estimate == .invalid {
                    Text("Enter whole hours, 1 to 9999.")
                        .font(.caption2)
                        .foregroundStyle(palette.error)
                }

                StreakTargetPicker(daysPerWeek: $streakDaysPerWeek)
            }

            // Says what converting does to the history, because that is the
            // question the toggle raises: nothing is lost either way.
            Text(tracking
                 ? "Keeps lifetime hours under Projects in History. Pomodoros already logged here count."
                 : "Tracked day by day, like any category. Its pomodoros stay in your history."
                   + (hadEstimate ? " Its estimate is forgotten." : ""))
                .font(.caption2)
                .foregroundStyle(palette.textDim)
                .fixedSize(horizontal: false, vertical: true)

            if let onFinish {
                // On its own line: beside Cancel and Done it would not fit
                // the popover's 230pt, and it is a different kind of act —
                // they close a draft, this ends the project. It acts at
                // once rather than through Done: finishing is not part of
                // the draft, and Reopen in History undoes it. For the same
                // reason it waits while the draft holds an unsaved edit —
                // it would finish with the stored values and drop the edit
                // without a word (`ProjectDraft`). The running session's
                // reason is the one shown when both hold: saving the draft
                // would not unblock Finish, ending the session would.
                Button("Finish project") {
                    isPresented = false
                    onFinish()
                }
                .buttonStyle(HoverTextButtonStyle())
                .font(.caption)
                .disabled(!canFinish || hasUnsavedDraft)
                .help(!canFinish
                      ? "Finish the running session first"
                      : hasUnsavedDraft
                        ? "Save or cancel the change first"
                        : "Take it off the Focus tab and keep its card in History")
            }

            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { isPresented = false }
                    .keyboardShortcut(.cancelAction)
                Button("Done", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(12)
        .frame(width: 230)
        // Paints its own background for the reason `AddCategoryForm` gives:
        // `.themed(palette)` swaps the environment's `colorScheme` but cannot
        // repaint the NSPopover's material, and Synthwave's look is one no
        // system material carries. The `foregroundStyle` goes with it — the
        // panel's ambient text colour does not survive the crossing into the
        // popover's separate window.
        .foregroundStyle(palette.text)
        .background { if palette.paintsBackground { palette.background } }
    }

    private func save() {
        // Return in the field reaches here whatever the button's state.
        guard canSave else { return }
        apply(tracking ? ProjectInfo(estimateHours: estimate.value,
                                     streakDaysPerWeek: streakDaysPerWeek) : nil)
        isPresented = false
    }
}

/// Which streak a project keeps: every day, or so many days a week.
///
/// Shared by the options popover and the add form, the two places a project
/// is described, so the choice reads the same in both. A binding to the
/// stored form — nil for every day — rather than a mode and a number the
/// caller would have to fold together itself.
struct StreakTargetPicker: View {
    @Binding var daysPerWeek: Int?

    /// What the stepper last held, so a look at "Every day" and back does
    /// not forget the number. Three to start: the commonest "few times a
    /// week", and far enough from both ends to step either way.
    @State private var days: Int
    @Environment(\.palette) private var palette

    init(daysPerWeek: Binding<Int?>) {
        _daysPerWeek = daysPerWeek
        _days = State(initialValue: daysPerWeek.wrappedValue ?? 3)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Streak")
                .font(.caption)
                .foregroundStyle(palette.textDim)

            SegmentedControl(
                items: [(value: false, label: "Every day"), (value: true, label: "Weekly")],
                selection: Binding(get: { daysPerWeek != nil },
                                   set: { daysPerWeek = $0 ? days : nil }),
                accessibilityLabel: "Streak")

            if daysPerWeek != nil {
                Stepper(value: Binding(get: { days },
                                       set: { days = $0; daysPerWeek = $0 }),
                        in: ProjectInfo.streakDaysRange) {
                    Text("\(days) \(days == 1 ? "day" : "days") a week")
                        .font(.caption.monospacedDigit())
                }
                .accessibilityLabel("Days a week")

                // The unit changes with the choice, and the flame alone
                // would not say so until the second week.
                Text("The flame counts weeks in a row you worked on it that many days.")
                    .font(.caption2)
                    .foregroundStyle(palette.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
