import SwiftUI
import SwiftData
import Charts

/// 统计与回顾：按周 / 月查看完成率、用时、估时准确度，并回顾拖延与即将到期的任务
struct StatsView: View {
    @Environment(AppState.self) private var appState

    @Query private var tasks: [TaskItem]
    @Query private var blocks: [TimeBlock]

    @State private var period: StatsPeriod = .week
    @State private var anchor = Date()
    @State private var selectedDate: Date?
    @State private var showDailyTable = false

    /// 为 false 时不包 ScrollView（ImageRenderer 无法渲染滚动视图，供截图测试使用）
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
        .navigationTitle("统计")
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

    // MARK: - 头部

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(period == .week ? "每周回顾" : "每月回顾")
                    .font(.largeTitle.bold())
                Text(rangeTitle)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("周期", selection: $period) {
                ForEach(StatsPeriod.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Button { anchor = period.shift(anchor, by: -1) } label: { Image(systemName: "chevron.left") }
                .help("上一\(period.title)")
            Button(period == .week ? "本周" : "本月") { anchor = Date() }
                .disabled(isCurrentPeriod)
            Button { anchor = period.shift(anchor, by: 1) } label: { Image(systemName: "chevron.right") }
                .help("下一\(period.title)")
        }
    }

    private var rangeTitle: String {
        let last = interval.end.addingTimeInterval(-1)
        return "\(Fmt.monthDay(interval.start)) – \(Fmt.monthDay(last))"
    }

    // MARK: - 指标

    private func kpiRow(_ s: PeriodStats) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            StatTile(title: "完成任务", value: "\(s.completed.count)",
                     detail: s.completed.isEmpty ? "本期还没有完成的任务" : nil)
            StatTile(title: "按时完成率",
                     value: s.onTimeRate.map { percent($0) } ?? "—",
                     detail: s.ratedCount == 0 ? "无可评估任务" : "\(s.onTimeCount)/\(s.ratedCount) 按时")
            StatTile(title: "实际用时", value: Fmt.duration(s.actualTime),
                     detail: "计划 \(Fmt.duration(s.plannedTime))")
            StatTile(title: "延长次数", value: "\(s.extensionCount)",
                     detail: s.averageDelayDays.map { String(format: "拖延任务平均 %.1f 天", $0) } ?? "没有拖延完成的任务")
        }
    }

    // MARK: - 每日用时

    private func dailyCard(_ s: PeriodStats) -> some View {
        SectionCard(title: "每日用时") {
            if s.plannedTime == 0 && s.actualTime == 0 {
                Text("这段时间没有时间块。")
                    .foregroundStyle(.secondary)
            } else {
                dailyChart(s)
                    .frame(height: 220)
                DisclosureGroup("查看数据", isExpanded: $showDailyTable) {
                    dailyTable(s)
                        .padding(.top, 6)
                }
                .font(.callout)
            }
        }
    }

    private func dailyChart(_ s: PeriodStats) -> some View {
        let selected = selectedDate.flatMap { s.day(containing: $0) }
        return Chart {
            if let selected {
                RectangleMark(x: .value("日期", selected.day, unit: .day))
                    .foregroundStyle(Color.primary.opacity(0.06))
                    .annotation(position: .top, spacing: 4,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        DayTooltip(day: selected)
                    }
            }
            ForEach(s.days) { d in
                BarMark(x: .value("日期", d.day, unit: .day), y: .value("小时", d.planned / 3600))
                    .foregroundStyle(by: .value("类型", "计划"))
                    .position(by: .value("类型", "计划"))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
                BarMark(x: .value("日期", d.day, unit: .day), y: .value("小时", d.actual / 3600))
                    .foregroundStyle(by: .value("类型", "实际"))
                    .position(by: .value("类型", "实际"))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
            }
        }
        .chartForegroundStyleScale(["计划": ChartPalette.planned, "实际": ChartPalette.actual])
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
                    if let h = value.as(Double.self) { Text("\(h, specifier: "%g") 小时") }
                }
            }
        }
    }

    private func dailyTable(_ s: PeriodStats) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 24, verticalSpacing: 4) {
            GridRow {
                Text("日期").gridColumnAlignment(.leading)
                Text("计划")
                Text("实际")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            ForEach(s.days.filter { $0.planned > 0 || $0.actual > 0 }) { d in
                GridRow {
                    Text(Fmt.day(d.day))
                    Text(Fmt.duration(d.planned))
                    Text(Fmt.duration(d.actual))
                }
                .font(.callout.monospacedDigit())
            }
        }
    }

    // MARK: - 各项目

    private func projectCard(_ s: PeriodStats) -> some View {
        SectionCard(title: "各项目实际用时") {
            let rows = s.byProject.filter { $0.actual > 0 }
            if rows.isEmpty {
                Text("暂无已确认的用时。").foregroundStyle(.secondary)
            } else {
                // 项目名放在条形上方，数值直接标在条形末端，不需要坐标轴
                Chart(rows) { p in
                    BarMark(x: .value("小时", p.actual / 3600),
                            y: .value("项目", p.id.uuidString),
                            height: .fixed(10))
                        .foregroundStyle(Color(hex: p.colorHex))
                        .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3))
                        .annotation(position: .top, alignment: .leading, spacing: 4) {
                            Text(p.title.isEmpty ? "未命名项目" : p.title)
                                .font(.callout)
                                .foregroundStyle(.primary)
                        }
                        .annotation(position: .trailing, spacing: 6) {
                            Text("\(Fmt.duration(p.actual)) · 完成 \(p.completedCount)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartXScale(range: .plotDimension(endPadding: 120))
                .frame(height: CGFloat(rows.count) * 44)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 估时准确度

    private func estimateCard(_ s: PeriodStats) -> some View {
        SectionCard(title: "估时准确度") {
            if s.estimates.isEmpty {
                Text("本期完成的任务还没有实际用时记录。").foregroundStyle(.secondary)
            } else {
                if let bias = s.estimateBias {
                    Text(bias >= 0 ? "总体比预计多用 \(percent(bias))" : "总体比预计少用 \(percent(-bias))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                ForEach(s.estimates.prefix(6)) { row in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.task.displayTitle).lineLimit(1)
                            Text("预计 \(Fmt.duration(row.estimated)) · 实际 \(Fmt.duration(row.actual))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 4)
                        DeviationLabel(deviation: row.deviation)
                    }
                }
                if s.estimates.count > 6 {
                    Text("还有 \(s.estimates.count - 6) 个任务").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 回顾

    private func reviewCard(_ s: PeriodStats) -> some View {
        SectionCard(title: "回顾") {
            ReviewList(title: "本期拖延完成", empty: "没有拖延完成的任务 🎉", tasks: s.lateCompleted) { task in
                Text("拖延 \(task.delayDays() ?? 0) 天").foregroundStyle(.orange)
            }
            Divider()
            ReviewList(title: "目前逾期未完成", empty: "没有逾期任务", tasks: s.overdueOpen) { task in
                Text("计划 \(task.plannedDue.map(Fmt.dayTime) ?? "—")").foregroundStyle(.orange)
            }
            Divider()
            ReviewList(title: "下\(period.title)到期", empty: "下\(period.title)没有到期的任务", tasks: s.upcoming) { task in
                Text(task.plannedDue.map(Fmt.dayTime) ?? "—").foregroundStyle(.secondary)
            }
        }
    }

    private func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }
}

// MARK: - 组件

private struct StatTile: View {
    let title: String
    let value: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(value).font(.system(size: 26, weight: .semibold)).monospacedDigit()
            Text(detail ?? " ").font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
            Text(Fmt.day(day.day)).font(.caption.weight(.semibold))
            row("计划", day.planned, ChartPalette.planned)
            row("实际", day.actual, ChartPalette.actual)
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.1)))
    }

    private func row(_ name: String, _ t: TimeInterval, _ color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(name).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(Fmt.duration(t)).monospacedDigit()
        }
        .font(.caption)
    }
}

private struct DeviationLabel: View {
    let deviation: Double

    var body: some View {
        let pct = Int((deviation * 100).rounded())
        let (text, icon, color): (String, String, Color) = {
            if abs(pct) <= 10 { return ("准确", "checkmark", .green) }
            if pct > 0 { return ("超出 \(pct)%", "arrow.up", .orange) }
            return ("少用 \(-pct)%", "arrow.down", .secondary)
        }()
        Label(text, systemImage: icon)
            .font(.caption.weight(.medium))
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
                .font(.subheadline.weight(.semibold))
            if tasks.isEmpty {
                Text(empty).font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(tasks.prefix(8)) { task in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color(hex: task.colorHex))
                            .frame(width: 4, height: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(task.displayTitle).lineLimit(1)
                            Text(task.pathDescription).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        trailing(task).font(.callout)
                    }
                }
                if tasks.count > 8 {
                    Text("还有 \(tasks.count - 8) 个").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
