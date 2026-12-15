import SwiftUI
import AppKit

// MARK: - The list

/// History's "Projects" grouping: one card per project, in ranking order.
///
/// Its own `View`, deliberately, rather than more branches in
/// `HistoryTab.body`. That body re-evaluates on every pointer move over the
/// History graph (its hover point is `@State` there), and the stats below are
/// a pass over every record. As a separate view this only re-evaluates when
/// the model changes.
struct ProjectList: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.palette) private var palette

    /// Which card is expanded, by normalized name; one at a time. By name
    /// rather than id so `--open-project` can ask for one.
    @State private var open: String? = PreviewOverrides.openProject.map(Category.normalized)

    var body: some View {
        let projects = model.settings.categories.filter(\.isProject)
        // Newest first: the one just finished is the one being looked for.
        let finished = model.settings.finishedProjects.sorted { $0.finishedOn > $1.finishedOn }
        // One pass for every card, live and finished, not one pass per card.
        let stats = model.projectStats()
        VStack(spacing: 10) {
            ForEach(projects) { category in
                let key = Category.normalized(category.name)
                ProjectCard(name: category.name,
                            estimateHours: category.project?.estimateHours,
                            stats: stats[key] ?? ProjectStats(),
                            isOpen: open == key,
                            toggle: { open = open == key ? nil : key },
                            // `open` is left as it is, on purpose: the key is
                            // the name, so the finished row it becomes opens
                            // already expanded, right where the eye is.
                            onFinish: { _ = model.finishProject(id: category.id) },
                            canFinish: model.canFinishProject(id: category.id))
            }

            if !finished.isEmpty {
                Text("Finished")
                    .font(.caption)
                    .foregroundStyle(palette.textDim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, projects.isEmpty ? 0 : 4)
                    .accessibilityAddTraits(.isHeader)

                ForEach(finished) { entry in
                    let key = Category.normalized(entry.name)
                    // Closures and values, not the model: the row's Remove
                    // opens a popover, and popover content never reads
                    // `@EnvironmentObject`.
                    FinishedProjectRow(entry: entry,
                                       stats: stats[key] ?? ProjectStats(),
                                       isOpen: open == key,
                                       toggle: { open = open == key ? nil : key },
                                       onReopen: { _ = model.reopenProject(id: entry.id) },
                                       onRemove: { model.removeFinishedProject(id: entry.id) })
                }
            }
        }
    }
}

// MARK: - A live project's card

/// One project: its totals always, its trend and outlook when expanded.
///
/// Expands in place rather than opening a popover. The detail is part of
/// what the tab is showing, not a dialog about it, and `PanelTabScroller`
/// already measures content that grows.
struct ProjectCard: View {
    let name: String
    let estimateHours: Int?
    let stats: ProjectStats
    let isOpen: Bool
    let toggle: () -> Void
    /// nil hides the control.
    var onFinish: (() -> Void)? = nil
    /// False while a session aimed at this project is in flight — see
    /// `AppModel.canFinishProject`.
    var canFinish = true

    @Environment(\.palette) private var palette

    var body: some View {
        TrendTooltipHost(weeks: stats.weeks) { trend in
            VStack(alignment: .leading, spacing: 8) {
                Button(action: toggle) { summary }
                    .buttonStyle(.plain)
                    .accessibilityHint(isOpen ? "Hides the details" : "Shows the details")
                if isOpen { detail(trend) }
            }
            .padding(TrendTooltipHost<EmptyView>.horizontalInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground(cornerRadius: 11)
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(name)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                // `palette.text`, with no glow. The card has two accent
                // gradients — the progress bar below and, once open, the
                // trend bars — and neither glows (no shadow on either), and
                // the count lines and a hairline stand between them. A neon
                // total beside the neon bar would be the two-light-sources
                // bloom Theming warns of. The trend bars are all at full
                // strength at rest; only while one week is hovered do the
                // others drop to 40%.
                Text(HoursFormat.text(minutes: stats.minutes))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(.caption2)
                    .foregroundStyle(palette.textDim)
            }

            if let estimateHours {
                HStack(spacing: 6) {
                    ProjectProgressBar(fraction: stats.fraction(ofEstimateHours: estimateHours))
                    // Through `ProjectReadout`, not a literal: a
                    // `LocalizedStringKey` grouped 9999 as "9,999".
                    Text(ProjectReadout.estimate(hours: estimateHours))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(palette.textDim)
                }
            }

            // Counts and recent work, or "Not started" alone for a project
            // with nothing logged — see `ProjectReadout.summaryLines`.
            ForEach(ProjectReadout.summaryLines(stats), id: \.self) { line in
                Text(line)
                    .font(.caption)
                    .foregroundStyle(palette.textDim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        // Collapsed here, inside the label, not on the Button — applied to
        // the Button it replaces the button's own element and the card comes
        // out with no press action. `CategoryRow.selectButton` has the full
        // account; it was measured through the Accessibility API.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(ProjectReadout.accessibilityValue(stats, estimateHours: estimateHours))
    }

    @ViewBuilder
    private func detail(_ trend: ProjectTrend) -> some View {
        // A drawn hairline, not `Divider`: that is AppKit chrome and takes
        // its colour from the system, not the palette.
        Rectangle()
            .fill(palette.hairline)
            .frame(height: 1)
            .accessibilityHidden(true)

        if !stats.weeks.isEmpty {
            trend
            Text(stats.weeksTruncated
                 ? "Hours per week · last \(ProjectStats.maxWeeks) weeks"
                 : "Hours per week")
                .font(.caption2)
                .foregroundStyle(palette.textDim)
        }

        Text([ProjectReadout.span(stats, finishedOn: nil), ProjectReadout.pace(stats)]
                .compactMap { $0 }
                .joined(separator: " · "))
            .font(.caption)
            .foregroundStyle(palette.textDim)

        if let outlook = ProjectReadout.outlook(stats) {
            Text(outlook)
                .font(.caption)
        }

        if let onFinish {
            HStack {
                Spacer()
                // No confirmation: Reopen, one row down, undoes it. The
                // style branches on `ControlState`, so disabled looks dead.
                Button("Finish project", action: onFinish)
                    .buttonStyle(HoverTextButtonStyle())
                    .font(.caption)
                    .disabled(!canFinish)
                    .help(canFinish
                          ? "Take it off the Focus tab and keep its card here"
                          : "Finish the running session first")
                    .accessibilityLabel("Finish \(name)")
            }
        }
    }
}

// MARK: - A finished project's row

/// A finished project: its name over one line of total and dates, and when
/// expanded what it took and the two ways out.
///
/// No pace and no projection. There is nothing left to project.
struct FinishedProjectRow: View {
    let entry: FinishedProject
    let stats: ProjectStats
    let isOpen: Bool
    let toggle: () -> Void
    let onReopen: () -> Void
    let onRemove: () -> Void

    @Environment(\.palette) private var palette
    @State private var confirmingRemoval = false

    var body: some View {
        TrendTooltipHost(weeks: stats.weeks) { trend in
            VStack(alignment: .leading, spacing: 8) {
                Button(action: toggle) { summary }
                    .buttonStyle(.plain)
                    .accessibilityHint(isOpen ? "Hides the details" : "Shows the details")
                if isOpen { detail(trend) }
            }
            // The live card's horizontal inset, which the trend's hover card
            // is clamped inside; less air vertically, because a closed row
            // is two short lines and sits under a heading of its own.
            .padding(.horizontal, TrendTooltipHost<EmptyView>.horizontalInset)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground(cornerRadius: 11)
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "flag.checkered")
                    .font(.caption)
                    .foregroundStyle(palette.textDim)
                    .accessibilityHidden(true)
                Text(entry.name)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(.caption2)
                    .foregroundStyle(palette.textDim)
            }
            // Its own line rather than beside the name: with a year on both
            // dates it is most of the card's width, and sharing a line would
            // truncate one of them.
            Text(ProjectReadout.finishedLine(stats, finishedOn: entry.finishedOn))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(palette.textDim)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        // Inside the label, not on the Button — see `ProjectCard.summary`.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.name)
        .accessibilityValue(ProjectReadout.finishedAccessibilityValue(
            stats, estimateHours: entry.estimateHours, finishedOn: entry.finishedOn))
    }

    @ViewBuilder
    private func detail(_ trend: ProjectTrend) -> some View {
        Rectangle()
            .fill(palette.hairline)
            .frame(height: 1)
            .accessibilityHidden(true)

        Text(ProjectReadout.counts(stats))
            .font(.caption)
            .foregroundStyle(palette.textDim)

        if let comparison = ProjectReadout.estimateComparison(stats,
                                                              estimateHours: entry.estimateHours) {
            Text(comparison)
                .font(.caption)
                .foregroundStyle(palette.textDim)
        }

        if !stats.weeks.isEmpty {
            trend
            Text(stats.weeksTruncated
                 ? "Hours per week · last \(ProjectStats.maxWeeks) weeks"
                 : "Hours per week")
                .font(.caption2)
                .foregroundStyle(palette.textDim)
        }

        HStack(spacing: 14) {
            Spacer()
            Button("Reopen", action: onReopen)
                .buttonStyle(HoverTextButtonStyle())
                .font(.caption)
                .help("Put it back on the Focus tab, at the bottom of the list")
                .accessibilityLabel("Reopen \(entry.name)")

            Button("Remove") { confirmingRemoval = true }
                // Quiet until hovered, then warns — the editor's remove
                // control uses the same emphasis.
                .buttonStyle(HoverTextButtonStyle(emphasis: .destructive))
                .font(.caption)
                .help("Remove this card — its pomodoros stay in your history")
                .accessibilityLabel("Remove \(entry.name)")
                // A popover, not an alert: an alert takes key status from
                // the panel, which dismisses when it loses it. Its own
                // window, so the theme is applied again and the action goes
                // in as a closure.
                .popover(isPresented: $confirmingRemoval, arrowEdge: .bottom) {
                    RemoveCategoryConfirmation(
                        name: entry.name,
                        isPresented: $confirmingRemoval,
                        message: "Only this card is removed. Its pomodoros stay in your history, and adding the name back later reunites it with them.",
                        remove: onRemove)
                    .themed(palette)
                }
        }
    }
}

// MARK: - Shared pieces

/// How far along the estimate, as a bar. Decorative: the text beside it
/// says the same thing, and VoiceOver hears it in the card's value.
struct ProjectProgressBar: View {
    let fraction: Double
    @Environment(\.palette) private var palette

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(palette.hairline)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(colors: [palette.accent, palette.accent2],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: geo.size.width * fraction)
                }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Hours per week, one bar per week, oldest first, on a fixed grid of
/// `ProjectStats.maxWeeks` slots with the latest week in the last one.
///
/// Fixed, not divided by the project's own week count, so bars are one
/// width on every card, cards line up in time, and a young project is an
/// honest sliver at the right instead of a few full-width slabs —
/// `TrendLayout` has the account. Empty lead-in slots draw nothing, not a
/// stub: "had not started" must not look like "a week with no work".
/// `lit`, `hovered` and the forced `--hover-graph` index all stay in *week*
/// space, so the tooltip host and `ProjectReadout.weekTooltip` never see a
/// slot.
///
/// The strip tracks the pointer and reports it; it does not draw the hover
/// card. `TrendTooltipHost` does, for the reason `Sparkline.hoverReporter`
/// spells out at length: an overlay on the strip paints *as part of the
/// strip*, and the strip's siblings in the card paint over it.
struct ProjectTrend: View {
    /// The coordinate space the hover is reported in: the card. Named, and
    /// set by `TrendTooltipHost`.
    static let space = "projectCard"

    let weeks: [WeekStat]
    /// The week to keep lit — a real hover or a preview's forced one.
    let lit: Int?
    @Binding var hovered: Int?
    /// The pointer, in `ProjectTrend.space`.
    @Binding var point: CGPoint?
    var height: CGFloat = 28

    @Environment(\.palette) private var palette

    /// Slots in the grid — the most weeks `ProjectStats` ever hands over.
    static let slots = ProjectStats.maxWeeks

    var body: some View {
        let peak = max(1, weeks.map(\.minutes).max() ?? 1)
        let leadIn = max(0, Self.slots - weeks.count)
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<Self.slots, id: \.self) { slot in
                let index = slot - leadIn
                if weeks.indices.contains(index) {
                    // A small fixed radius, not a `Capsule`. Chosen when a
                    // young project's few columns were wider than the strip
                    // is tall and a capsule turned a full week into a circle;
                    // on the fixed grid columns are narrow, and the square
                    // shoulders still read as a height where a capsule's
                    // round end would eat a third of a short bar.
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(LinearGradient(colors: [palette.accent, palette.accent2],
                                             startPoint: .top, endPoint: .bottom))
                        // Only the hovered week stays lit, as on the History
                        // chart, so the card can't be read as some other week's.
                        .opacity(lit == nil || lit == index ? 1 : 0.4)
                        .frame(maxWidth: .infinity)
                        // A 2pt stub for an idle week: a gap you can still point at.
                        .frame(height: max(2, CGFloat(weeks[index].minutes) / CGFloat(peak) * height))
                } else {
                    // Lead-in: holds its slot so every bar keeps the grid's
                    // width, and draws nothing.
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: 0)
                }
            }
        }
        .frame(height: height, alignment: .bottom)
        // On top: a bar is hit-testable and would otherwise eat the hover.
        .overlay { tracker }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hours per week")
        .accessibilityValue(ProjectReadout.trendSummary(weeks))
    }

    private var tracker: some View {
        GeometryReader { geo in
            // Where this strip sits inside the card, so a point measured here
            // can be handed up in the card's coordinates.
            let frame = geo.frame(in: .named(Self.space))
            Rectangle()
                .fill(.clear)
                .contentShape(Rectangle())
                // A tracking area, not a gesture — which is why it works in
                // the non-activating panel where drag sessions never start.
                // `.local` is safe here, unlike in the reorder drag: nothing
                // this hover does moves the strip it is measured in.
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let local):
                        // Equal columns over the whole grid, ignoring the
                        // drawn gaps, so an idle week's 2pt stub is as
                        // reachable as a busy one — `SparklineLayout` has the
                        // reasoning — and nil over the lead-in, so no
                        // tooltip names a week before the project began.
                        hovered = TrendLayout.week(atX: local.x,
                                                   width: geo.size.width,
                                                   slots: Self.slots,
                                                   filled: weeks.count)
                        point = CGPoint(x: frame.minX + local.x, y: frame.minY + local.y)
                    case .ended:
                        hovered = nil
                        point = nil
                    }
                }
                // A render has no pointer, so a forced hover gets its
                // week's centre — past the lead-in, over the bar it names.
                // `onAppear`, not a computed value: writing state during
                // layout is how SwiftUI gets an update loop.
                .onAppear {
                    guard let forced = PreviewOverrides.hoveredGraphIndex,
                          let x = TrendLayout.centerX(ofWeek: forced,
                                                      width: geo.size.width,
                                                      slots: Self.slots,
                                                      filled: weeks.count)
                    else { return }
                    point = CGPoint(x: frame.minX + x, y: frame.midY)
                }
        }
    }
}

/// Owns a trend's hover and draws its card over whatever it wraps.
///
/// The wrapped content is a whole project card. The hover card hangs off
/// *that*, not off the trend strip inside it, so it is above every one of the
/// card's children by construction — see `ProjectTrend`. Generic so the live
/// card and the finished row share one copy of the hover plumbing.
struct TrendTooltipHost<Content: View>: View {
    let weeks: [WeekStat]
    @ViewBuilder let content: (ProjectTrend) -> Content

    /// The cards' horizontal padding, which the hover card stays inside.
    static var horizontalInset: CGFloat { 10 }

    @Environment(\.palette) private var palette
    // Here rather than on `ProjectList`: a pointer move then re-evaluates one
    // card, whose stats are handed in, instead of the list that computes them.
    @State private var hovered: Int?
    @State private var point: CGPoint?
    // Starts .zero, so a newly shown card lays out once at the wrong place
    // before the preference below lands. Invisible at 60Hz — the same
    // accepted cost as `HistoryTab.tooltipSize`.
    @State private var tooltipSize: CGSize = .zero

    /// A real pointer, or a preview's forced week. The forced index is
    /// range-checked because `--hover-graph` is shared with the History
    /// graphs, where 200 is a legitimate index into a year.
    private var effectiveHover: Int? {
        if let hovered { return hovered }
        guard let forced = PreviewOverrides.hoveredGraphIndex, weeks.indices.contains(forced)
        else { return nil }
        return forced
    }

    /// What the hover card is opaque *against*. `HoverTooltip` alone is all
    /// but transparent in Classic, and this card lands on the text above the
    /// trend. `SparklineHoverCard.ground` has the full account; the colour is
    /// the same one for the same reason.
    private var ground: Color {
        palette.paintsBackground ? palette.bgBottom : Color(nsColor: .windowBackgroundColor)
    }

    var body: some View {
        content(ProjectTrend(weeks: weeks, lit: effectiveHover, hovered: $hovered, point: $point))
            .coordinateSpace(name: ProjectTrend.space)
            .overlay(alignment: .topLeading) { tooltip }
    }

    @ViewBuilder
    private var tooltip: some View {
        if let index = effectiveHover, weeks.indices.contains(index), let cursor = point {
            GeometryReader { geo in
                // Clamped inside the card's 10pt horizontal padding, not its
                // outer frame: at the first and last week a card clamped to
                // the frame sat flush over the card's border. Done by
                // shifting into the inset space and back, so
                // `TooltipPlacement` and its other callers are untouched.
                let inset = Self.horizontalInset
                let inner = TooltipPlacement.origin(
                    cursor: CGPoint(x: cursor.x - inset, y: cursor.y),
                    tooltip: tooltipSize,
                    in: CGSize(width: max(0, geo.size.width - 2 * inset), height: geo.size.height))
                let at = CGPoint(x: inner.x + inset, y: inner.y)
                HoverTooltip(text: ProjectReadout.weekTooltip(weeks[index]))
                    // Radius 6 to match `HoverTooltip`'s own corners.
                    .background { RoundedRectangle(cornerRadius: 6).fill(ground) }
                    .background {
                        GeometryReader { card in
                            Color.clear.preference(key: TooltipSizeKey.self, value: card.size)
                        }
                    }
                    .offset(x: at.x, y: at.y)
            }
            .onPreferenceChange(TooltipSizeKey.self) { tooltipSize = $0 }
            // Never intercept the pointer: the card would fight the hover
            // that summons it.
            .allowsHitTesting(false)
        }
    }
}
