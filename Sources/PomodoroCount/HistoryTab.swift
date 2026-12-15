import SwiftUI
import AppKit
import Charts
import UniformTypeIdentifiers

// MARK: - History

struct HistoryTab: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.palette) private var palette
    // Week unless a preview asked for another: the Year heatmap is otherwise
    // unreachable headlessly, since nothing can drive the picker in a render.
    @State private var range: ChartRange =
        PreviewOverrides.historyRange.flatMap(ChartRange.init(rawValue:)) ?? .week
    // "By day" unless a preview asked for another — the same reason `range`
    // reads `historyRange`: nothing can drive the switch in a render.
    @State private var grouping: Grouping =
        Grouping.named(PreviewOverrides.historyGrouping) ?? .day
    @State private var hoveredIndex: Int?
    @State private var hoverPoint: CGPoint?
    // Starts .zero and keeps the previous card's size across hovers, so a
    // newly-shown card lays out once at the wrong width before the
    // preference below lands. Invisible at 60Hz — not a bug.
    @State private var tooltipSize: CGSize = .zero

    enum ChartRange: String, CaseIterable {
        case week = "Week", month = "Month", year = "Year"
        var days: Int {
            switch self {
            case .week: return 7
            case .month: return 30
            case .year: return 365
            }
        }
    }

    enum Grouping: String, CaseIterable {
        case day = "By day", category = "By category", projects = "Projects"

        /// The grouping with this label, compared without regard to case —
        /// it arrives from `--history-grouping`, typed by hand.
        static func named(_ label: String?) -> Grouping? {
            guard let label else { return nil }
            return allCases.first { $0.rawValue.caseInsensitiveCompare(label) == .orderedSame }
        }

        /// The segments the switch lists. Empty with categories off: there is
        /// no switch then. Projects is offered only when there is a project,
        /// live or finished, to show, so History is unchanged for anyone who
        /// has never made one.
        static func offered(categoriesEnabled: Bool, hasProjects: Bool) -> [Grouping] {
            guard categoriesEnabled else { return [] }
            return allCases.filter { $0 != .projects || hasProjects }
        }

        /// What a selection becomes when the switch stops offering it. Only
        /// Projects ever needs to move: the last project can go while it is
        /// selected, and a selection with no segment leaves nothing lit, so
        /// it drops to By day. By category is hidden only with the whole
        /// switch, when the list shows days anyway, so it is kept for when
        /// categories come back.
        static func fallback(for selection: Grouping, offered: [Grouping]) -> Grouping {
            selection == .projects && !offered.contains(.projects) ? .day : selection
        }
    }

    var body: some View {
        // Only the visible grouping's full pass runs — series and
        // categoryTotals each walk the window's records, and body
        // re-evaluates on every model change: a log, an undo, any settings
        // edit — and, now that hoverPoint is @State on this view too, every
        // pointer move over the graph. stats used to be its own pass
        // (history(days:)); it's derived from series below instead, so a
        // hover doesn't cost two full passes over the records on every move.
        let showsCategoryBreakdown = grouping == .category && model.settings.categoriesEnabled
        // Offered only when there is a project to show, so History is
        // unchanged for anyone who has never made one.
        let offered = Grouping.offered(categoriesEnabled: model.settings.categoriesEnabled,
                                       hasProjects: model.hasProjects)
        let offersProjects = offered.contains(.projects)
        let showsProjects = grouping == .projects && offersProjects
        let series = model.dailySeries(days: range.days)
        // Equivalent to history(days: range.days) — same window, same
        // startOfDay bucketing — just newest-first instead of oldest-first
        // and without the zero-count days. Pinned in HistoryTests so this
        // substitution can't drift from what history(days:) actually does.
        let stats = showsCategoryBreakdown ? [] : series.reversed().filter { $0.count > 0 }
        let categoryTotals = showsCategoryBreakdown ? model.categoryTotals(days: range.days) : []
        let isEmpty = showsCategoryBreakdown ? categoryTotals.isEmpty : stats.isEmpty
        PanelTabScroller {
            // 14 rather than the panel's usual 10: this tab is dense with
            // distinct sections — picker, chart, tiles, picker, list — and
            // they read as one slab without the extra air between them.
            VStack(spacing: 14) {
            SegmentedControl(
                items: ChartRange.allCases.map { (value: $0, label: $0.rawValue) },
                selection: $range,
                accessibilityLabel: "Chart range")

            // A year of daily bars is texture pretending to be data; the
            // heatmap grid is the honest form at that scale.
            Group {
                if range == .year {
                    HeatmapView(stats: series, hovered: $hoveredIndex,
                                hoverPoint: $hoverPoint)
                } else {
                    chart(series)
                }
            }
            // On the graph's own container, so the card's coordinates and the
            // cursor's are the same space. Not inside the Canvas — that clips,
            // and a card flipped below a 40pt heatmap is entirely outside it.
            .overlay(alignment: .topLeading) { tooltip(series) }

            HStack(spacing: 8) {
                statTile("This week", model.weekCount)
                statTile("All time", model.totalCount)
            }

            if model.totalCount > 0 {
                Button("Export CSV…", action: exportCSV)
                    .buttonStyle(HoverTextButtonStyle())
                    .font(.caption)
                    .help("Save your whole history as a spreadsheet")
                    .accessibilityHint("Saves your whole history as a spreadsheet file")
            }

            if !offered.isEmpty {
                SegmentedControl(
                    items: offered.map { (value: $0, label: $0.rawValue) },
                    selection: $grouping,
                    accessibilityLabel: "Group history by")
            }

            if showsProjects {
                // Its own view, so this body's hover state — which
                // re-evaluates on every pointer move over the graph above —
                // does not recompute every project's stats.
                ProjectList()
            } else if isEmpty {
                Text("No pomodoros logged yet.")
                    .font(.caption)
                    .foregroundStyle(palette.textDim)
                    .frame(maxWidth: .infinity, minHeight: 40)
            } else {
                // No scroller of its own and no hand-picked cap any more: the
                // whole tab scrolls inside the screen-derived frame below, the
                // way Settings does, so the list gets whatever height the
                // display can spare. Lazy because Year puts 365 rows here.
                LazyVStack(spacing: 10) {
                    if showsCategoryBreakdown {
                        let maxCount = max(1, categoryTotals.map(\.count).max() ?? 1)
                        ForEach(categoryTotals) { t in
                            HistoryBar(label: t.name, count: t.count, maxCount: maxCount)
                        }
                    } else {
                        let maxCount = max(1, stats.map(\.count).max() ?? 1)
                        ForEach(stats) { s in
                            HistoryBar(label: model.dayLabel(s.date),
                                       count: s.count, maxCount: maxCount)
                        }
                    }
                }
            }
            }
            .onChange(of: range) { hoveredIndex = nil; hoverPoint = nil }
            // The last project can be removed or converted back while this
            // grouping is selected. The switch then stops listing it, and a
            // selection with no segment would leave nothing highlighted.
            // `initial`, because a grouping can also *start* unoffered:
            // `--history-grouping Projects` against a store with no project
            // rendered a switch with no segment lit.
            .onChange(of: offersProjects, initial: true) {
                grouping = Grouping.fallback(
                    for: grouping,
                    offered: Grouping.offered(categoriesEnabled: model.settings.categoriesEnabled,
                                              hasProjects: model.hasProjects))
            }
        }
    }

    private func exportCSV() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = model.csvFilename
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true

        // A menu-bar-only app is never the active app, so without this the save
        // sheet opens behind whatever the user was looking at.
        NSApp.activate(ignoringOtherApps: true)

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try model.csvExport().write(to: url, atomically: true, encoding: .utf8)
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Couldn't save the export"
            alert.runModal()
        }
    }

    @ViewBuilder private func chart(_ series: [DayStat]) -> some View {
        let hovered = effectiveHover
        Chart(Array(series.enumerated()), id: \.element.id) { item in
            BarMark(
                x: .value("Day", item.element.date, unit: .day),
                y: .value("Pomodoros", item.element.count)
            )
            .cornerRadius(3)
            .foregroundStyle(LinearGradient(
                colors: [palette.accent, palette.accent2],
                startPoint: .top, endPoint: .bottom))
            // Only the hovered bar stays lit, so the card at the pointer
            // can't be read as describing some other day.
            .opacity(hovered == nil || hovered == item.offset ? 1 : 0.45)
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(palette.hairline)
                AxisValueLabel().foregroundStyle(palette.textDim)
            }
        }
        .accessibilityLabel("Pomodoros per day, last \(range.days) days")
        .chartXAxis {
            if range == .week {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow))
                        .foregroundStyle(palette.textDim)
                }
            } else {
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisGridLine().foregroundStyle(palette.hairline)
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        .foregroundStyle(palette.textDim)
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let point):
                            // `plotFrame` is where the bars actually are: the
                            // leading y-axis makes the plot narrower than the
                            // view, and hand-computing that inset would drift
                            // the moment an axis label got wider.
                            guard let plot = proxy.plotFrame,
                                  let date: Date = proxy.value(atX: point.x - geo[plot].origin.x)
                            else { hoveredIndex = nil; hoverPoint = nil; return }
                            hoveredIndex = HistoryReadout.index(for: date, in: series)
                            hoverPoint = point
                        case .ended:
                            hoveredIndex = nil
                            hoverPoint = nil
                        }
                    }
                    .onAppear {
                        // Same reason as the heatmap: a render has no pointer.
                        // The bar's own x, at mid-height of the plot.
                        //
                        // `position(forX:)` returns the *leading edge* of the
                        // date's band, not its centre, and the bands are not
                        // exactly plotWidth/count wide — measuring one step
                        // off the scale is exact whatever padding Charts puts
                        // around the temporal domain. (plotWidth/count was
                        // tried first: ~0.5pt off mid-row, but +4pt / −10pt at
                        // the row's own ends — precisely the indices this flag
                        // exists to check.) Measured against a render: without
                        // the half-step the card sat left of the bar it named.
                        guard let forced = PreviewOverrides.hoveredGraphIndex,
                              series.indices.contains(forced),
                              series.count >= 2,
                              let plot = proxy.plotFrame,
                              let x = proxy.position(forX: series[forced].date)
                        else { return }
                        // No neighbour past the last index, so borrow the
                        // previous step — the one other case position(forX:)
                        // can't supply a forward pair for.
                        let neighbor = forced + 1 < series.count ? forced + 1 : forced - 1
                        guard let neighborX = proxy.position(forX: series[neighbor].date)
                        else { return }
                        let step = abs(neighborX - x)
                        hoverPoint = CGPoint(x: geo[plot].origin.x + x + step / 2,
                                             y: geo[plot].midY)
                    }
            }
        }
        .frame(height: 108)
    }

    private func statTile(_ title: String, _ value: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(value)")
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(palette.neon ? palette.cool : palette.text)
                .neonGlow(palette.cool, enabled: palette.neon, radius: 6, opacity: 0.5)
            Text(title)
                .font(.caption2)
                .foregroundStyle(palette.textDim)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .cardBackground(cornerRadius: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(value) \(value == 1 ? "pomodoro" : "pomodoros")")
    }

    /// The effective hover: a real pointer, or a preview's forced one.
    private var effectiveHover: Int? { hoveredIndex ?? PreviewOverrides.hoveredGraphIndex }

    @ViewBuilder private func tooltip(_ series: [DayStat]) -> some View {
        if let text = HistoryReadout.tooltip(hoveredIndex: effectiveHover,
                                             series: series, dayLabel: model.dayLabel),
           let cursor = hoverPoint {
            GeometryReader { geo in
                let at = TooltipPlacement.origin(cursor: cursor, tooltip: tooltipSize,
                                                 in: geo.size)
                HoverTooltip(text: text)
                    .background {
                        GeometryReader { card in
                            Color.clear.preference(key: TooltipSizeKey.self, value: card.size)
                        }
                    }
                    .offset(x: at.x, y: at.y)
            }
            .onPreferenceChange(TooltipSizeKey.self) { tooltipSize = $0 }
            // Never intercept the pointer: the card would fight the hover that
            // summons it.
            .allowsHitTesting(false)
        }
    }
}

/// One bar row in the History list — used by both groupings so they stay
/// visually identical.
private struct HistoryBar: View {
    let label: String
    let count: Int
    let maxCount: Int
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(palette.textDim)
                .frame(width: 84, alignment: .leading)
                .lineLimit(1)
                .truncationMode(.tail)
            GeometryReader { geo in
                Capsule()
                    .fill(LinearGradient(colors: [palette.accent, palette.accent2],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(4, geo.size.width * CGFloat(count) / CGFloat(maxCount)))
                    .frame(maxHeight: .infinity, alignment: .center)
                    .neonGlow(palette.accent, enabled: palette.neon, radius: 4, opacity: 0.5)
            }
            .frame(height: 11)
            Text("\(count)")
                .font(.caption.monospacedDigit())
                .frame(width: 24, alignment: .trailing)
        }
        .padding(.vertical, 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(count) \(count == 1 ? "pomodoro" : "pomodoros")")
    }
}
