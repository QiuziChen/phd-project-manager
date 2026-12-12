import SwiftUI
import SwiftData
import Charts

/// Weekly and monthly statistics, estimates, and deadlines.
struct StatsView: View {
    @Environment(AppState.self) private var appState

    @Query private var tasks: [TaskItem]
    @Query private var blocks: [TimeBlock]

    @State private var period: StatsPeriod = .week
    @State private var anchor = Date()
    @State private var selectedDate: Date?
    @State private var showDailyTable = false

    /// Disable scrolling for ImageRenderer snapshots.
    var scrolls = true

    private let cal = Calendar.app

    private var interval: DateInterval { period.interval(containing: anchor) }
    private var isCurrentPeriod: Bool { interval.contains(appState.now) }

    private var stats: PeriodStats {
        PeriodStats(
            tasks: tasks,
            blocks: blocks,
            interval: interval,
            next: period.interval(containing: period.shift(anchor, by: 1)),
            now: appState.now
        )
    }

    var body: some View {
        Group {
            if scrolls {
                ScrollView { content }
            } else {
                content
            }
        }
        .navigationTitle("Statistics")
        .toolbar { periodToolbar }
    }

    private var content: some View {
        let stats = stats
        return VStack(alignment: .leading, spacing: 20) {
            header
            kpiRow(stats)
            dailyCard(stats)
            HStack(alignment: .top, spacing: 16) {
                projectCard(stats)
                estimateCard(stats)
            }
            reviewCard(stats)
            ReviewNoteCard(
                period: period,
                interval: interval,
                summary: ReviewNoteStore.summary(stats),
                onSelectPeriod: { anchor = $0 }
            )
            .id("\(period.rawValue)-\(interval.start.timeIntervalSinceReferenceDate)")
        }
        .padding(24)
        .frame(maxWidth: 900, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(period == .week ? L10n.text("Weekly Review") : L10n.text("Monthly Review"))
                    .font(.appLargeTitle.bold())
                Text(rangeTitle)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    /// Lives in the window toolbar, like Calendar's week controls, so every page keeps the same
    /// title bar height (an empty toolbar collapses it and shifts the window buttons).
    @ToolbarContentBuilder
    private var periodToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button { anchor = period.shift(anchor, by: -1) } label: {
                Label("Previous \(period.title)", systemImage: "chevron.left")
            }
            .keyboardShortcut(.leftArrow, modifiers: .command)
            .help("Previous \(period.title) (⌘←)")
            Button(period == .week ? L10n.text("This Week") : L10n.text("This Month")) { anchor = Date() }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(isCurrentPeriod)
            Button { anchor = period.shift(anchor, by: 1) } label: {
                Label("Next \(period.title)", systemImage: "chevron.right")
            }
            .keyboardShortcut(.rightArrow, modifiers: .command)
            .help("Next \(period.title) (⌘→)")
        }
        ToolbarItem(placement: .primaryAction) {
            Picker("Period", selection: $period) {
                ForEach(StatsPeriod.allCases) { Text($0.title.capitalized).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
    }

    private var rangeTitle: String {
        let last = interval.end.addingTimeInterval(-1)
        return "\(Fmt.monthDay(interval.start)) – \(Fmt.monthDay(last))"
    }

    // MARK: - Metrics

    private func kpiRow(_ s: PeriodStats) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            StatTile(title: "Tasks completed", value: "\(s.completed.count)",
                     detail: s.completed.isEmpty ? L10n.text("No tasks completed this period") : nil)
            StatTile(title: "On-time rate",
                     value: s.onTimeRate.map { percent($0) } ?? "—",
                     detail: s.ratedCount == 0 ? L10n.text("No tasks with a planned due date") : L10n.text("\(s.onTimeCount)/\(s.ratedCount) on time"))
            StatTile(title: "Actual time", value: Fmt.duration(s.actualTime),
                     detail: L10n.text("Planned: \(Fmt.duration(s.plannedTime))"))
            StatTile(title: "Work sessions", value: "\(s.sessionCount)", detail: nil)
        }
    }

    // MARK: - Daily hours

    private func dailyCard(_ s: PeriodStats) -> some View {
        SectionCard(title: "Daily Hours") {
            if s.plannedTime == 0 && s.actualTime == 0 {
                Text("No time blocks in this period.")
                    .foregroundStyle(.secondary)
            } else {
                dailyChart(s)
                    .frame(height: 220)
                DisclosureGroup("View Data", isExpanded: $showDailyTable) {
                    dailyTable(s)
                        .padding(.top, 6)
                }
                .font(.appCallout)
            }
        }
    }

    private func dailyChart(_ s: PeriodStats) -> some View {
        let selected = selectedDate.flatMap { s.day(containing: $0) }
        let planned = L10n.text("Planned")
        let actual = L10n.text("Actual")
        return Chart {
            if let selected {
                RectangleMark(x: .value("Date", selected.day, unit: .day))
                    .foregroundStyle(Color.primary.opacity(0.06))
                    .annotation(position: .top, spacing: 4,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        DayTooltip(day: selected)
                    }
            }
            ForEach(s.days) { d in
                BarMark(x: .value("Date", d.day, unit: .day), y: .value("Hours", d.planned / 3600))
                    .foregroundStyle(by: .value("Type", planned))
                    .position(by: .value("Type", planned))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
                BarMark(x: .value("Date", d.day, unit: .day), y: .value("Hours", d.actual / 3600))
                    .foregroundStyle(by: .value("Type", actual))
                    .position(by: .value("Type", actual))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
            }
        }
        .chartForegroundStyleScale([planned: ChartPalette.planned, actual: ChartPalette.actual])
        .chartLegend(position: .top, alignment: .leading, spacing: 10)
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: period == .week ? 1 : 7)) { value in
                AxisTick().foregroundStyle(Color.secondary.opacity(0.4))
                AxisValueLabel(centered: period == .week) {
                    if let date = value.as(Date.self) {
                        Text(period == .week ? Fmt.weekday(date) : Fmt.monthDay(date))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.18))
                AxisValueLabel {
                    if let h = value.as(Double.self) { Text("\(h, specifier: "%g") hr") }
                }
            }
        }
    }

    private func dailyTable(_ s: PeriodStats) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 24, verticalSpacing: 4) {
            GridRow {
                Text("Date").gridColumnAlignment(.leading)
                Text("Planned")
                Text("Actual")
            }
            .font(.appCallout.weight(.semibold))
            .foregroundStyle(.secondary)
            ForEach(s.days.filter { $0.planned > 0 || $0.actual > 0 }) { d in
                GridRow {
                    Text(Fmt.day(d.day))
                    Text(Fmt.duration(d.planned))
                    Text(Fmt.duration(d.actual))
                }
                .font(.appCallout.monospacedDigit())
            }
        }
    }

    // MARK: - Projects

    private func projectCard(_ s: PeriodStats) -> some View {
        SectionCard(title: "Actual Time by Project") {
            let rows = s.byProject.filter { $0.actual > 0 }
            if !rows.isEmpty {
                // Label each bar directly with its project and value.
                Chart(rows) { p in
                    BarMark(x: .value("Hours", p.actual / 3600),
                            y: .value("Projects", p.id.uuidString),
                            height: .fixed(10))
                        .foregroundStyle(Palette.color(p.colorHex))
                        .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3))
                        .annotation(position: .top, alignment: .leading, spacing: 4) {
                            Text(p.title.isEmpty ? L10n.text("Untitled project") : p.title)
                                .font(.appCallout)
                                .foregroundStyle(.primary)
                        }
                        .annotation(position: .trailing, spacing: 6) {
                            Text("\(Fmt.duration(p.actual)) · Completed: \(p.completedCount)")
                                .font(.appCallout)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartXScale(range: .plotDimension(endPadding: 120))
                .frame(height: CGFloat(rows.count) * 44)
            }
            if s.standaloneTime > 0 {
                LabeledContent("Standalone events", value: Fmt.duration(s.standaloneTime))
                    .font(.appCallout)
            } else if rows.isEmpty {
                Text("No confirmed time yet.").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Estimate accuracy

    private func estimateCard(_ s: PeriodStats) -> some View {
        SectionCard(title: "Estimate Accuracy") {
            if s.estimates.isEmpty {
                Text("No actual time recorded for completed tasks this period.").foregroundStyle(.secondary)
            } else {
                if let bias = s.estimateBias {
                    Text(bias >= 0 ? L10n.text("\(percent(bias)) over estimate overall") : L10n.text("\(percent(-bias)) under estimate overall"))
                        .font(.appCallout)
                        .foregroundStyle(.secondary)
                }
                ForEach(s.estimates.prefix(6)) { row in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.task.displayTitle).lineLimit(1)
                            Text("Estimated \(Fmt.duration(row.estimated)) · Actual \(Fmt.duration(row.actual))")
                                .font(.appCallout)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 4)
                        DeviationLabel(deviation: row.deviation)
                    }
                }
                if s.estimates.count > 6 {
                    Text("\(s.estimates.count - 6) more tasks").font(.appCallout).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Review

    private func reviewCard(_ s: PeriodStats) -> some View {
        SectionCard(title: "Review") {
            ReviewList(title: L10n.text("Completed Late"), empty: L10n.text("No tasks completed late"), tasks: s.lateCompleted) { task in
                Text("\(task.delayDays() ?? 0) days late").foregroundStyle(.orange)
            }
            if let days = s.averageDelayDays {
                Text("Late tasks averaged \(days, specifier: "%.1f") days overdue")
                    .font(.appCallout).foregroundStyle(.secondary)
            }
            Divider()
            ReviewList(title: L10n.text("Overdue Tasks"), empty: L10n.text("No overdue tasks"), tasks: s.overdueOpen) { task in
                Text("Planned: \(task.plannedDue.map(Fmt.dayTime) ?? "—")").foregroundStyle(.orange)
            }
            Divider()
            ReviewList(title: L10n.text("Due next \(period.title)"), empty: L10n.text("No tasks due next \(period.title)"), tasks: s.upcoming) { task in
                Text(task.plannedDue.map(Fmt.dayTime) ?? "—").foregroundStyle(.secondary)
            }
        }
    }

    private func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }
}

// MARK: - Components

private struct StatTile: View {
    let title: LocalizedStringKey
    let value: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.appCallout).foregroundStyle(.secondary)
            Text(value).font(.app(size: 26, weight: .semibold)).monospacedDigit()
            Text(detail ?? " ").font(.appCallout).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct DayTooltip: View {
    let day: DayHours

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(Fmt.day(day.day)).font(.appCallout.weight(.semibold))
            row("Planned", day.planned, ChartPalette.planned)
            row("Actual", day.actual, ChartPalette.actual)
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.1)))
    }

    private func row(_ name: LocalizedStringKey, _ t: TimeInterval, _ color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(name).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(Fmt.duration(t)).monospacedDigit()
        }
        .font(.appCallout)
    }
}

private struct DeviationLabel: View {
    let deviation: Double

    var body: some View {
        let pct = Int((deviation * 100).rounded())
        let (text, icon, color): (String, String, Color) = {
            if abs(pct) <= 10 { return (L10n.text("On estimate"), "checkmark", .green) }
            if pct > 0 { return (L10n.text("\(pct)% over"), "arrow.up", .orange) }
            return (L10n.text("\(-pct)% under"), "arrow.down", .secondary)
        }()
        Label(text, systemImage: icon)
            .font(.appCallout.weight(.medium))
            .foregroundStyle(color)
            .labelStyle(.titleAndIcon)
    }
}

private struct ReviewList<Trailing: View>: View {
    let title: String
    let empty: String
    let tasks: [TaskItem]
    @ViewBuilder var trailing: (TaskItem) -> Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tasks.isEmpty ? title : "\(title) · \(tasks.count)")
                .font(.appSubheadline.weight(.semibold))
            if tasks.isEmpty {
                Text(empty).font(.appCallout).foregroundStyle(.secondary)
            } else {
                ForEach(tasks.prefix(8)) { task in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Palette.color(task.colorHex))
                            .frame(width: 4, height: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(task.displayTitle).lineLimit(1)
                            Text(task.pathDescription).font(.appCallout).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        trailing(task).font(.appCallout)
                    }
                }
                if tasks.count > 8 {
                    Text("\(tasks.count - 8) more").font(.appCallout).foregroundStyle(.secondary)
                }
            }
        }
    }
}
