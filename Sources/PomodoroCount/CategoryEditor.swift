import SwiftUI
import AppKit

/// The Settings page's category editor: the list of categories, the row that
/// edits one, and the forms for adding and removing them. Split out of
/// `SettingsTab`, which was doing this and app preferences in one file.

/// The little form behind "Add category".
///
/// A popover rather than an NSAlert: an alert takes key status away from the
/// menu bar panel, which dismisses the moment it loses focus — you would name a
/// category and come back to a closed panel. A popover stays inside the panel's
/// own window.
///
/// The model is passed in rather than read from the environment. SwiftUI has
/// historically been inconsistent about propagating `@EnvironmentObject` into
/// popover content, and the failure mode is a crash rather than a glitch.
struct AddCategoryForm: View {
    /// What the form adds. Task mode differs in the caption, a goal stepper,
    /// and which model method Add calls; everything else — name field,
    /// availability check, the "taken" message, Cancel/Add, the Synthwave
    /// background fix — is identical, and should not exist twice.
    enum Kind { case category, task }

    @ObservedObject var model: AppModel
    @Binding var isPresented: Bool
    var kind: Kind = .category

    @State private var name = ""
    /// Task mode only. Defaults to 1 rather than 0: a task with no goal is not
    /// a task, and the model refuses one.
    @State private var goal = 1
    /// Category mode only: whether the new row is a project. Local, because
    /// it is a choice about this one row — `kind` stays the caller's choice
    /// between a standing row and a task.
    @State private var asProject = false
    /// The estimate as typed. Read through `ProjectEstimate.parse`.
    @State private var estimateText = ""
    /// Project mode only: nil is a streak counted every day.
    @State private var streakDaysPerWeek: Int?
    @FocusState private var nameFocused: Bool
    @Environment(\.palette) private var palette

    private var estimate: ProjectEstimate { ProjectEstimate.parse(estimateText) }

    /// `isCategoryNameAvailable` already rejects empty, whitespace-only, and
    /// anything colliding with a category or the fallback name, so it can drive
    /// the button state directly. A project additionally needs an estimate
    /// that is either empty or readable.
    private var canAdd: Bool {
        model.isCategoryNameAvailable(name) && (!asProject || estimate != .invalid)
    }

    private var caption: String {
        if kind == .task { return "Today's task" }
        return asProject ? "New project" : "New category"
    }

    private var trimmed: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(caption)
                .font(.caption)
                .foregroundStyle(palette.textDim)

            if kind == .category {
                // Here, not a second "Add project" button in Settings: the
                // two forms would be the same form, and starting a project is
                // a few-times-a-year act that does not earn its own button.
                SegmentedControl(
                    items: [(value: false, label: "Category"), (value: true, label: "Project")],
                    selection: $asProject,
                    accessibilityLabel: "Category or project")
            }

            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($nameFocused)
                .onSubmit(add)
                .accessibilityLabel(kind == .task ? "Task name"
                                    : (asProject ? "New project name" : "New category name"))

            // Say why Add is disabled rather than leaving a dead button. Stays
            // quiet while the field is still empty — that isn't a mistake yet.
            // The name alone, not `canAdd`: that now covers the estimate too,
            // so it can no longer stand in for "the name is taken".
            if !trimmed.isEmpty && !model.isCategoryNameAvailable(name) {
                // A finished project's name is reserved, and "taken" would
                // send the user hunting through a list it isn't in.
                Text(model.isFinishedProjectName(name)
                     ? "That's a finished project — reopen it from History."
                     : "That name is already taken.")
                    .fixedSize(horizontal: false, vertical: true)
                    .font(.caption2)
                    .foregroundStyle(palette.error)
            }

            if kind == .task {
                Stepper(value: $goal, in: 1...20) {
                    Text("\(goal) \(goal == 1 ? "pomodoro" : "pomodoros")")
                        .font(.caption.monospacedDigit())
                }
                .accessibilityLabel("Pomodoros for this task")
            }

            if kind == .category && asProject {
                TextField("Hours estimate (optional)", text: $estimateText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                    .accessibilityLabel("Estimate in hours, optional")

                // Same rule as the taken name: a dead Add button says why.
                if estimate == .invalid {
                    Text("Enter whole hours, 1 to 9999.")
                        .font(.caption2)
                        .foregroundStyle(palette.error)
                }

                StreakTargetPicker(daysPerWeek: $streakDaysPerWeek)
            }

            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { isPresented = false }
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAdd)
            }
        }
        .padding(12)
        .frame(width: 200)
        // `.themed(palette)`, applied by the caller (`SettingsTab`, since a
        // popover is its own window), only swaps the SwiftUI environment's
        // `colorScheme` — it does not repaint the NSPopover's own background
        // material, which is what actually shows through the padding above.
        // `RootView.swift`'s `.background { if palette.paintsBackground { … } }`
        // is the established fix: Classic's `paintsBackground` is false, so the
        // system's own (light) material still shows there, but Synthwave's is
        // true because its look cannot be carried by any system material.
        // Without this the form stayed light-grey under Synthwave, carrying a
        // correctly-dark text field on a light card, and the "New category"
        // caption — `palette.textDim`, a pale lavender — washed out to almost
        // nothing.
        .foregroundStyle(palette.text)
        .background { if palette.paintsBackground { palette.background } }
        .onAppear { nameFocused = true }
    }

    private func add() {
        // Return in either text field reaches here whatever the button's
        // state, so the guard the button shows has to be the guard that runs.
        guard canAdd else { return }
        let added: Bool
        switch kind {
        case .category:
            added = model.addCategory(
                name: name, dailyGoal: 1,
                project: asProject ? ProjectInfo(estimateHours: estimate.value,
                                                 streakDaysPerWeek: streakDaysPerWeek) : nil)
        case .task:
            added = model.addTask(name: name, goal: goal)
        }
        guard added else { return }
        name = ""
        goal = 1
        estimateText = ""
        streakDaysPerWeek = nil
        isPresented = false
    }
}

/// Confirms removing a category, so a single mis-click on a control the size of
/// a full stop can't quietly take a category off the panel.
///
/// A popover rather than an alert or a `confirmationDialog`, for the reason
/// `AddCategoryForm` gives: either of those takes key status away from the menu
/// bar panel, which dismisses the moment it loses focus — the confirmation
/// would outlive the panel it was confirming something in.
///
/// It says what survives, because "remove" reads far more final than it is:
/// nothing is deleted, the category is archived. Its pomodoros stay in the
/// history, the totals and the CSV export, and adding the same name back
/// reunites it with them.
struct RemoveCategoryConfirmation: View {
    let name: String
    @Binding var isPresented: Bool
    /// What survives the removal. Defaults to the category wording; a
    /// finished project's card passes its own, because there the pomodoros
    /// were never going anywhere and only the card is at stake. Between
    /// `isPresented` and `remove`, so the trailing-closure call sites keep
    /// compiling unchanged.
    var message = "Its pomodoros stay in your history. Adding the name back later reunites it with them."
    let remove: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Remove “\(name)”?")
                .font(.callout.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)

            Text(message)
                .font(.caption2)
                .foregroundStyle(palette.textDim)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { isPresented = false }
                    .keyboardShortcut(.cancelAction)
                // Deliberately not `.defaultAction`: Return should not be able
                // to carry out a destructive action the user opened this to
                // think about. Esc cancels; removing takes a click.
                Button("Remove", role: .destructive) {
                    isPresented = false
                    remove()
                }
            }
        }
        .padding(12)
        .frame(width: 230)
        // Paints its own background for the reason `AddCategoryForm` gives
        // above: `.themed(palette)` swaps the environment's `colorScheme` but
        // cannot repaint the NSPopover's material, and Synthwave's look is one
        // no system material carries. The `foregroundStyle` goes with it rather
        // than being redundant — the title below deliberately has no colour of
        // its own, and `RootView`'s ambient one does not survive the crossing
        // into the popover's separate window, so it was drawing in the system's
        // near-black against a background about to become near-black too.
        .foregroundStyle(palette.text)
        .background { if palette.paintsBackground { palette.background } }
    }
}

/// A name field with the draft + reject-and-snap-back contract every rename
/// in Settings shares: edits accumulate in a local draft, submit hands the
/// draft to the model, and a rejection (empty, collision) snaps the field
/// back to the name the model still has rather than keeping one it refused.
/// On success the field resyncs to the trimmed value the model stored.
///
/// One view rather than the same dozen lines in each rename site — the
/// contract is behavioral, and two copies had already begun to be a place
/// where a fix to one could silently miss the other. Takes closures, not the
/// model: it can be hosted anywhere, including popover content, where
/// `@EnvironmentObject` does not reliably reach.
struct CommittableNameField: View {
    let accessibilityLabel: String
    /// The model's current value — read at appearance and again on each
    /// rejection, so the snap-back is always to what the model actually has.
    let current: () -> String
    /// Attempts the rename; false means rejected, and the field snaps back.
    let commit: (String) -> Bool

    @State private var draft = ""
    @State private var rejected = false
    @Environment(\.palette) private var palette

    var body: some View {
        TextField("Name", text: $draft)
            .textFieldStyle(.roundedBorder)
            .foregroundStyle(rejected ? palette.error : palette.text)
            .onSubmit(submit)
            .onAppear { draft = current() }
            // Red means "the model refused what you submitted", and it should
            // lift the moment the user starts over. The guard matters: the
            // rejection branch of submit() programmatically snaps `draft` back
            // to the stored name, and without it that very assignment would
            // clear the flag it had just set — the red would never show at
            // all. A change *away* from the stored name can only be typing.
            .onChange(of: draft) { _, new in
                if rejected && new != current() { rejected = false }
            }
            .accessibilityLabel(accessibilityLabel)
    }

    private func submit() {
        if commit(draft) {
            rejected = false
            draft = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            rejected = true
            draft = current()
        }
    }
}

/// One editable category: rename in place, adjust its goal, or archive it.
struct CategorySettingsRow: View {
    let category: Category
    @EnvironmentObject var model: AppModel
    @Environment(\.palette) private var palette
    @State private var confirmingRemoval = false
    @State private var showingOptions = false

    var body: some View {
        HStack(spacing: 6) {
            // A fixed slot on every row, empty for a standing category, so the
            // name fields stay one column: a marker shown only on task rows
            // pushed theirs ~19pt right of the rest, which made the list read
            // as two ragged lists. Measured in the headless render.
            Group {
                if category.isTask {
                    // Tasks are listed here rather than hidden: this is the
                    // one place that shows every category, and a hidden row
                    // that still takes the target would be a mystery. The
                    // mark says why it will be gone tomorrow.
                    Image(systemName: "sun.max")
                        .font(.caption)
                        .foregroundStyle(palette.textDim)
                        .help("Today only — disappears tomorrow")
                        .accessibilityLabel("Today only")
                } else if category.isProject {
                    Image(systemName: "flag")
                        .font(.caption)
                        .foregroundStyle(palette.textDim)
                        .help("Project — tracks lifetime hours")
                        .accessibilityLabel("Project")
                } else {
                    Color.clear.accessibilityHidden(true)
                }
            }
            .frame(width: 12, height: 12)

            CommittableNameField(
                accessibilityLabel: "Category name",
                current: { category.name },
                commit: { model.renameCategory(id: category.id, to: $0) })

            Stepper(value: Binding(
                get: { category.dailyGoal },
                set: { goal in
                    guard let i = model.settings.categories.firstIndex(where: { $0.id == category.id })
                    else { return }
                    model.settings.categories[i].dailyGoal = goal
                }
            ), in: 0...20) {
                Text("\(category.dailyGoal)")
                    .font(.caption.monospacedDigit())
            }
            .accessibilityLabel("\(category.name) daily goal")

            // A fixed slot on every row, empty for a task, for the reason the
            // marker slot above is one: a control present on only some rows
            // makes the name fields ragged.
            Group {
                if category.isTask {
                    Color.clear.accessibilityHidden(true)
                } else {
                    Button {
                        showingOptions = true
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    // `.action`: it rests in the interactive colour, like the
                    // `±` on a Focus row, so it reads as clickable. Never
                    // `.destructive`, which warns on hover and belongs to the
                    // remove control beside it.
                    .buttonStyle(HoverTextButtonStyle())
                    .help(category.isProject ? "Project options" : "Track as a project…")
                    .accessibilityLabel("Project options for \(category.name)")
                    .popover(isPresented: $showingOptions, arrowEdge: .bottom) {
                        // Closures built here, not a lookup inside the
                        // popover: `@EnvironmentObject` does not reliably
                        // reach popover content, and it crashes when it
                        // misses.
                        ProjectOptionsPopover(
                            name: category.name,
                            project: category.project,
                            isPresented: $showingOptions,
                            canFinish: model.canFinishProject(id: category.id),
                            onFinish: category.isProject
                                ? { _ = model.finishProject(id: category.id) }
                                : nil,
                            apply: { _ = model.setProject(id: category.id, $0) })
                        .themed(palette)
                    }
                }
            }
            .frame(width: 16, height: 16)

            Button {
                confirmingRemoval = true
            } label: {
                Image(systemName: "minus.circle")
            }
            // Not `.borderless`: that draws in AppKit's own control grey, which
            // no palette can reach, and it vanished into the Synthwave panel.
            .buttonStyle(HoverTextButtonStyle(emphasis: .destructive))
            .help("Remove — its pomodoros stay in your history")
            .accessibilityLabel("Remove \(category.name)")
            .popover(isPresented: $confirmingRemoval, arrowEdge: .bottom) {
                // `remove` is a closure built here rather than a lookup done
                // inside the popover, for the same reason `AddCategoryForm`
                // takes the model as a parameter: `@EnvironmentObject` does not
                // reliably reach popover content, and it crashes when it misses.
                RemoveCategoryConfirmation(name: category.name,
                                           isPresented: $confirmingRemoval) {
                    model.removeCategory(id: category.id)
                }
                .themed(palette)
            }
        }
    }

}

/// The editable list of the user's categories, reordered by dragging a row's
/// grip handle.
///
/// A plain `VStack` rather than a `List`. `List` synthesises `.onMove`, but its
/// drag starts anywhere in the row, and this row is a text field, a stepper and
/// a button edge to edge — there was nothing to grab, so the reordering it
/// offered was unreachable. A `List` nested in the Settings `ScrollView` also
/// opened a scroller of its own unless given an explicit height, which meant
/// hardcoding a row height and re-measuring it by hand whenever the row changed.
/// The stack drops both problems: the grip is the only drag source, and the row
/// height is measured at layout time.
struct CategoryList: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.palette) private var palette

    /// The gap between rows. Half the drag pitch, so it is named rather than
    /// inlined into the `VStack`.
    private static let spacing: CGFloat = 6

    /// The coordinate space the drag is measured in: the list itself, which
    /// does not move while a drag is running.
    ///
    /// It must not be `.local`. The gesture sits on the grip, and the gesture's
    /// own effects move the grip — `visualOffset` slides the row every event,
    /// and each committed move shifts its layout slot. Measured in the grip's
    /// own space, the translation chases a target its last value just moved:
    /// it accumulated at half the pointer's real travel, oscillating a point
    /// or two between events, and jumped a full pitch on the frame after each
    /// commit — which read as a second, spurious move and an immediate revert.
    /// That feedback was the stutter, and it was measured, not deduced: the
    /// pointer had travelled 46pt when the translation first read 23.
    private static let spaceName = "categoryList"

    /// One row's measured height. Zero until the first layout has run, which
    /// makes `pitch` zero too — see its doc comment for why that matters.
    @State private var rowHeight: CGFloat = 0
    @State private var drag: DragState?

    /// Which grip the pointer is over. An id rather than a `Bool` because every
    /// row's grip is built by the same function — a shared flag would light all
    /// of them at once.
    @State private var hoveredGrip: UUID?

    /// True only while a drag is actually live. `@GestureState` resets itself
    /// when a gesture is cancelled as well as when it ends, and a cancelled
    /// drag is the one case `onEnded` never reports — so this, not `drag`
    /// itself, is what can be trusted to say whether a gesture is still going.
    @GestureState private var dragIsLive = false

    /// A reorder in progress. `startIndex` is where the row was picked up,
    /// `currentIndex` where it sits now; they diverge as the drag commits moves,
    /// and the gap between them is what keeps the row under the pointer.
    private struct DragState {
        let id: UUID
        let startIndex: Int
        var currentIndex: Int
        var translation: CGFloat = 0
    }

    /// Distance from one row's top edge to the next. Zero, not just `spacing`,
    /// until a row has actually been measured — otherwise an unmeasured list
    /// would report a 6pt pitch and a short drag would fling a row the length
    /// of it. `Reorder.destination` treats a zero pitch as "cannot move yet",
    /// and this is what makes that guard reachable.
    private var pitch: CGFloat { rowHeight > 0 ? rowHeight + Self.spacing : 0 }

    /// Where the dragged row is drawn: the raw translation less the distance
    /// already absorbed by moves it has committed. Without that subtraction the
    /// row would jump a full slot away from the pointer every time it swapped.
    private var visualOffset: CGFloat {
        guard let drag else { return 0 }
        return drag.translation - CGFloat(drag.currentIndex - drag.startIndex) * pitch
    }

    var body: some View {
        VStack(spacing: Self.spacing) {
            ForEach(Array(model.settings.categories.enumerated()), id: \.element.id) { index, category in
                row(category, at: index)
            }
        }
        .coordinateSpace(name: Self.spaceName)
        // The normal path clears `drag` in `onEnded`. This catches the path
        // where `onEnded` never comes: the gesture state going false is
        // SwiftUI telling us the drag is over however it ended. Without it a
        // dead drag's indices survive to steer the next one.
        .onChange(of: dragIsLive) { _, live in
            if !live, drag != nil {
                // Resume here too, not only in `onEnded`. A cancelled drag
                // never reaches `onEnded`, and a suspend left unbalanced would
                // silently stop the app persisting anything at all.
                model.resumeSaves()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { drag = nil }
            }
        }
        // And once more for the path neither of the other two catches: this view
        // being torn out of the hierarchy while a drag is live, which is routine
        // here because the panel dismisses whenever it loses key status. Both
        // resumes above hang off state this view owns, so they go with it.
        // Since `suspendSaves()` became a depth count, a leak like that no
        // longer heals on the next drag the way the old flag's did — it would
        // stop the app persisting anything for the rest of the run. Guarded on a
        // live drag, and harmless if one of the others got there first:
        // `resumeSaves()` clamps at zero.
        .onDisappear {
            if drag != nil { model.resumeSaves() }
        }
    }

    private func row(_ category: Category, at index: Int) -> some View {
        let dragging = drag?.id == category.id
        return HStack(spacing: 6) {
            grip(for: category, at: index)
            CategorySettingsRow(category: category)
        }
        .background {
            // Every row is the same shape, so they all report the same height
            // and it does not matter which one lands last. Measured rather than
            // hardcoded: the old `List` needed a fixed row height that had to be
            // re-measured by hand whenever the row's font or padding changed.
            GeometryReader { geo in
                // `.task(id:)` rather than `.onChange(of:initial:)`: it runs
                // after the layout that produced the height, so writing state
                // here cannot land in the middle of a view update.
                Color.clear.task(id: geo.size.height) { rowHeight = geo.size.height }
            }
        }
        .offset(y: dragging ? visualOffset : 0)
        // The dragged row must not animate its own reorder, though its
        // neighbours should. A committed move changes this row's position
        // twice over: its layout slot moves one way and `visualOffset`
        // compensates the other, and the two only cancel if they happen at the
        // same instant. Animating the layout half made them disagree for the
        // length of the spring, so the row lurched a full row and sprang back
        // on every crossing — a drag read as jumping rather than as one
        // movement. Clearing the animation here leaves the neighbours' slide
        // animated and pins this row to the pointer.
        .transaction { if dragging { $0.animation = nil } }
        .scaleEffect(dragging ? 1.02 : 1)
        .shadow(color: .black.opacity(dragging ? 0.28 : 0), radius: 7, y: 3)
        // Lifted clear of its neighbours, so it passes over them rather than
        // under while it is being dragged.
        .zIndex(dragging ? 1 : 0)
        // A drag is the only way to reorder with a mouse, so VoiceOver and the
        // keyboard get these instead. They sit on the row, which already carries
        // the category's name, rather than on the grip, which is a bare glyph.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(category.name)
        .accessibilityAction(named: "Move up") { nudge(category, by: -1) }
        .accessibilityAction(named: "Move down") { nudge(category, by: 1) }
    }

    /// The drag handle. Deliberately not a `Button`: it performs no action when
    /// clicked, and button semantics would promise one. The reorder actions for
    /// VoiceOver and the keyboard live on the row instead.
    private func grip(for category: Category, at index: Int) -> some View {
        let lit = drag?.id == category.id || hoveredGrip == category.id
        return Image(systemName: "line.3.horizontal")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(lit ? palette.text : palette.textDim)
            .animation(.easeOut(duration: 0.12), value: hoveredGrip)
            .frame(width: 12, height: 22)
            .contentShape(Rectangle())
            .onHover { inside in
                hoveredGrip = inside ? category.id : (hoveredGrip == category.id ? nil : hoveredGrip)
                // The open hand is the macOS convention for "this can be
                // dragged"; the gesture swaps it for the closed one while a drag
                // is actually running.
                if inside {
                    NSCursor.openHand.set()
                } else if drag == nil {
                    // Only reclaim the cursor when no drag is running. A drag
                    // leaves this 12pt frame almost at once, and the closed hand
                    // set by the gesture has to survive that.
                    NSCursor.arrow.set()
                }
            }
            .gesture(dragGesture(for: category, at: index))
            .help("Drag to reorder")
            // Decorative to VoiceOver: the row it sits on already carries the
            // category's name and the Move up / Move down actions.
            .accessibilityHidden(true)
    }

    /// `minimumDistance: 3` so a stray click on the grip is not a reorder.
    private func dragGesture(for category: Category, at index: Int) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.spaceName))
            .updating($dragIsLive) { _, live, _ in live = true }
            .onChanged { value in
                // Initialize or reinitialize drag state if this is a fresh drag or a stale
                // drag left behind by an interrupted gesture. `onEnded` is not guaranteed to
                // fire — if the view is torn out of the hierarchy mid-gesture, the drag state
                // persists. Checking identity ensures we start fresh whenever the drag moves
                // to a different row, so stale `startIndex` or `currentIndex` cannot drive a
                // move on the wrong category.
                if drag?.id != category.id {
                    drag = DragState(id: category.id, startIndex: index, currentIndex: index)
                    NSCursor.closedHand.set()
                    // Every crossing moves the array, and each move would
                    // otherwise write the whole store to disk on the main
                    // actor, mid-gesture. One write, when the drag is over.
                    model.suspendSaves()
                }
                guard var state = drag else { return }
                state.translation = value.translation.height

                let destination = Reorder.destination(
                    from: state.startIndex,
                    current: state.currentIndex,
                    translation: state.translation,
                    pitch: pitch,
                    count: model.settings.categories.count)

                if destination != state.currentIndex {
                    // Where the row *is* afterwards, not where it was sent: a
                    // task may not be carried below a category nor a category
                    // above a task, so the model can stop the row short of
                    // `destination` — and an index that ran ahead of the row
                    // went on to reorder whichever row it then pointed at. See
                    // `dragCategory`. Stopped at the boundary, the row keeps
                    // following the pointer on screen and springs back to its
                    // slot on release, which is `visualOffset` doing its job.
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                        state.currentIndex = model.dragCategory(
                            from: state.currentIndex, towards: destination)
                    }
                }
                drag = state
            }
            .onEnded { _ in
                NSCursor.openHand.set()
                model.resumeSaves()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { drag = nil }
            }
    }

    /// Animates a one-slot nudge, so a keyboard move reads the same as a drag.
    /// A row at either end stays put — `nudgeCategory` ignores a destination off
    /// the end, so there is no special case here.
    ///
    /// Declines while a drag is live. A drag holds indices of its own that a
    /// nudge would shift out from under it, leaving it reordering a row the
    /// pointer is no longer on. The two ways of reordering are alternatives, not
    /// things to do at once, and the drag is the one already in progress.
    private func nudge(_ category: Category, by delta: Int) {
        guard drag == nil else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
            model.nudgeCategory(id: category.id, by: delta)
        }
    }
}
