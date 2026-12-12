import SwiftData
import SwiftUI

/// A work interval or the instant a task was completed. Keep the full interval for inspection.
struct TimelineEntry: Identifiable {
    let id: UUID
    let title: String
    let taskPath: String?
    let block: TimeBlock?
    let interval: DateInterval

    init(block: TimeBlock, work: DateInterval) {
        id = block.uid
        title = block.task?.displayTitle ?? block.displayTitle
        taskPath = block.task?.pathDescription
        self.block = block
        interval = work
    }

    init(completedTask: TaskItem, at end: Date) {
        id = completedTask.uid
        title = completedTask.displayTitle
        taskPath = completedTask.pathDescription
        block = nil
        interval = DateInterval(start: end, duration: 0)
    }

    var isCompletion: Bool { block == nil }

    var summary: String {
        if isCompletion { return L10n.text("\(title) · Completed \(Fmt.dayTime(interval.start))") }
        return "\(title) · \(Fmt.dayTime(interval.start)) · \(Fmt.duration(interval.duration))"
    }
}

struct TimelineGroup: Identifiable {
    let id: String
    let title: String
    let entries: [TimelineEntry]
    let duration: TimeInterval
    let children: [TimelineGroup]

    static func project(_ project: Project, during period: DateInterval) -> TimelineGroup {
        let milestones = project.sortedMilestones.compactMap { milestone -> TimelineGroup? in
            let tasks = milestone.sortedTasks.compactMap { task in
                activity(id: task.uid.uuidString, title: task.displayTitle, blocks: task.blocks,
                         task: task, during: period)
            }
            guard !tasks.isEmpty else { return nil }
            return aggregate(id: milestone.uid, title: milestone.title, children: tasks)
        }
        return aggregate(id: project.uid, title: project.title, children: milestones)
    }

    static func standalone(_ blocks: [TimeBlock], during period: DateInterval) -> TimelineGroup? {
        activity(id: "standalone", title: L10n.text("Standalone events"), blocks: blocks.filter(\.isStandalone),
                 task: nil, during: period)
    }

    private static func activity(id: String, title: String, blocks: [TimeBlock], task: TaskItem?,
                                 during period: DateInterval) -> TimelineGroup? {
        var entries: [TimelineEntry] = []
        var duration: TimeInterval = 0
        for block in blocks {
            guard let work = block.workInterval, let overlap = work.intersection(with: period),
                  overlap.duration > 0 else { continue }
            entries.append(TimelineEntry(block: block, work: work))
            duration += overlap.duration
        }
        if let task, let end = task.completedAt, end >= period.start && end < period.end {
            entries.append(TimelineEntry(completedTask: task, at: end))
        }
        guard !entries.isEmpty else { return nil }
        return TimelineGroup(id: id, title: title, entries: entries, duration: duration, children: [])
    }

    private static func aggregate(id: UUID, title: String, children: [TimelineGroup]) -> TimelineGroup {
        TimelineGroup(id: id.uuidString, title: title, entries: children.flatMap(\.entries),
                      duration: children.reduce(0) { $0 + $1.duration }, children: children)
    }
}

private enum TimelineRange: Int, CaseIterable {
    case day = 1, week = 7, fourWeeks = 28

    var title: String {
        switch self {
        case .day: L10n.text("Day")
        case .week: L10n.text("Week")
        case .fourWeeks: L10n.text("4 weeks")
        }
    }

    func interval(through date: Date, calendar: Calendar = .app) -> DateInterval {
        let last = calendar.startOfDay(for: date)
        let start = calendar.date(byAdding: .day, value: 1 - rawValue, to: last)!
        let end = calendar.date(byAdding: .day, value: 1, to: last)!
        return DateInterval(start: start, end: end)
    }

    func ticks(in period: DateInterval) -> [Date] {
        let step: Calendar.Component = self == .day ? .hour : .day
        let spacing = self == .day ? 6 : (self == .week ? 1 : 7)
        return stride(from: 0, to: self == .day ? 24 : rawValue, by: spacing).compactMap {
            Calendar.app.date(byAdding: step, value: $0, to: period.start)
        }
    }
}

struct ProjectTimelineView: View {
    @Query(sort: \Project.sortIndex) private var projects: [Project]
    @Query(filter: #Predicate<TimeBlock> { $0.standaloneTitle != nil }) private var standaloneBlocks: [TimeBlock]
    @State private var range = TimelineRange.fourWeeks
    @State private var endDay = Date()
    @State private var expanded: Set<String> = []
    @State private var selection: TimelineEntry?

    var body: some View {
        let period = range.interval(through: endDay)
        let projectGroups = projects.compactMap { project -> (TimelineGroup, Color)? in
            let group = TimelineGroup.project(project, during: period)
            guard !project.isArchived || !group.entries.isEmpty else { return nil }
            return (group, Palette.color(project.colorHex))
        }
        let standalone = TimelineGroup.standalone(standaloneBlocks, during: period)
        let groups = projectGroups + (standalone.map { [($0, Palette.color(Palette.neutral))] } ?? [])
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                rangePicker
                Spacer()
                DatePicker("Through", selection: $endDay, in: ...Date(), displayedComponents: .date)
                    .fixedSize()
            }
            if groups.contains(where: { !$0.0.entries.isEmpty }) {
                HStack(spacing: 16) {
                    Text("\(Fmt.duration(groups.reduce(0) { $0 + $1.0.duration })) recorded")
                        .font(.appHeadline)
                    Spacer()
                    HStack(spacing: 5) {
                        Capsule().frame(width: 16, height: 6)
                        Text("Work session")
                    }
                    HStack(spacing: 5) {
                        Circle().strokeBorder(lineWidth: 2).frame(width: 10, height: 10)
                        Text("Task completed")
                    }
                }
                .font(.appCallout)
                .foregroundStyle(.secondary)
                GeometryReader { geo in
                    let width = max(geo.size.width, 540)
                    let labelWidth = min(250, max(180, width * 0.31))
                    let plotWidth = width - labelWidth
                    let ticks = range.ticks(in: period)
                    ScrollView([.vertical, .horizontal]) {
                        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                            Section {
                                ForEach(groups, id: \.0.id) { group, color in
                                    ForEach(visibleRows(group), id: \.group.id) { row in
                                        rowView(row.group, depth: row.depth, color: color, period: period,
                                                labelWidth: labelWidth, plotWidth: plotWidth, ticks: ticks)
                                        Divider()
                                    }
                                }
                            } header: {
                                HStack(spacing: 0) {
                                    Text("Project / task")
                                        .font(.appCallout.weight(.semibold))
                                        .frame(width: labelWidth, alignment: .leading)
                                    ZStack(alignment: .topLeading) {
                                        ForEach(ticks, id: \.self) { tick in
                                            Text(range == .day ? Fmt.time(tick) : Fmt.monthDay(tick))
                                                .font(.appCaption)
                                                .offset(x: x(tick, in: period, width: plotWidth) + 3)
                                        }
                                    }
                                    .frame(width: plotWidth, alignment: .leading)
                                }
                                .padding(.vertical, 8)
                                .background(.background)
                            }
                        }
                        .frame(width: width)
                    }
                }
            } else {
                ContentUnavailableView("No recorded activity", systemImage: "chart.line.uptrend.xyaxis",
                    description: Text("Confirm a work session or complete a task to see it here. You can also select an earlier period."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(20)
        .navigationTitle("Project Timeline")
        .toolbar { navigation }
        .sheet(item: $selection) { entry in
            VStack(alignment: .leading, spacing: 12) {
                Text(entry.title).font(.appTitle2.bold())
                if let path = entry.taskPath, !path.isEmpty {
                    Text(path).font(.appCallout).foregroundStyle(.secondary)
                }
                if let block = entry.block {
                    LabeledContent("Recorded", value: formattedInterval(entry.interval))
                    LabeledContent("Time worked", value: Fmt.duration(entry.interval.duration))
                    LabeledContent("Scheduled", value: formattedInterval(DateInterval(start: block.start, end: block.end)))
                    if !block.progressNote.isEmpty {
                        Divider()
                        ScrollView {
                            Text(block.progressNote)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 140)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    LabeledContent("Completed", value: entry.interval.start.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(AppLanguage.current.locale)))
                }
                HStack { Spacer(); Button("Done") { selection = nil }.keyboardShortcut(.defaultAction) }
            }
            .padding(22)
            .frame(width: 460)
        }
    }

    private func formattedInterval(_ interval: DateInterval) -> String {
        (interval.start..<interval.end).formatted(Date.IntervalFormatStyle(date: .abbreviated, time: .shortened).locale(AppLanguage.current.locale))
    }

    private var rangePicker: some View {
        Picker("Period", selection: $range) {
            ForEach(TimelineRange.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .fixedSize()
    }

    @ToolbarContentBuilder
    private var navigation: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button { shift(-1) } label: { Label("Previous period", systemImage: "chevron.left") }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Button("Today") { endDay = Date() }
                .keyboardShortcut("t", modifiers: .command)
            Button { shift(1) } label: { Label("Next period", systemImage: "chevron.right") }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .disabled(Calendar.app.isDateInToday(endDay))
        }
    }

    private func shift(_ direction: Int) {
        if let shifted = Calendar.app.date(byAdding: .day, value: direction * range.rawValue, to: endDay) {
            endDay = min(shifted, Date())
        }
    }

    private func visibleRows(_ group: TimelineGroup, depth: Int = 0) -> [(group: TimelineGroup, depth: Int)] {
        var rows = [(group: group, depth: depth)]
        if expanded.contains(group.id) {
            for child in group.children {
                rows += visibleRows(child, depth: depth + 1)
            }
        }
        return rows
    }

    private func rowView(_ group: TimelineGroup, depth: Int, color: Color, period: DateInterval,
                         labelWidth: CGFloat, plotWidth: CGFloat, ticks: [Date]) -> some View {
        let marks = TimelineMark.layout(group.entries, in: period, width: plotWidth)
        let lanesHeight = CGFloat((marks.map(\.lane).max() ?? 0) + 1) * 19
        let height = max(38, lanesHeight + 8)
        let label = HStack(spacing: 5) {
            if !group.children.isEmpty {
                Image(systemName: expanded.contains(group.id) ? "chevron.down" : "chevron.right")
                    .font(.appCaption)
                    .frame(width: 12)
            }
            if depth == 0 { Circle().fill(color).frame(width: 8, height: 8) }
            Text(group.title)
                .font(depth == 0 ? .appHeadline : .appCallout)
                .lineLimit(1)
            Spacer(minLength: 2)
            Text(Fmt.duration(group.duration)).font(.appCaption).foregroundStyle(.secondary)
        }
        .padding(.leading, CGFloat(depth) * 12)
        .padding(.trailing, 8)
        .frame(width: labelWidth, height: height, alignment: .leading)
        .contentShape(Rectangle())
        .help(group.title)
        return HStack(spacing: 0) {
            if group.children.isEmpty {
                label
            } else {
                Button {
                    if expanded.contains(group.id) { expanded.remove(group.id) } else { expanded.insert(group.id) }
                } label: {
                    label
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(group.title), \(Fmt.duration(group.duration))")
                .accessibilityValue(expanded.contains(group.id) ? L10n.text("Expanded") : L10n.text("Collapsed"))
            }
            ZStack(alignment: .topLeading) {
                ForEach(ticks, id: \.self) { tick in
                    Rectangle().fill(.quaternary).frame(width: 1, height: height)
                        .offset(x: x(tick, in: period, width: plotWidth))
                }
                ForEach(marks) { mark in
                    Button { selection = mark.entry } label: {
                        Group {
                            if mark.entry.isCompletion {
                                Circle().strokeBorder(color, lineWidth: 2).frame(width: 10, height: 10)
                            } else {
                                Capsule().fill(color).frame(width: mark.width, height: 6)
                            }
                        }
                        .frame(width: mark.hitWidth, height: 18)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(mark.entry.summary)
                    .help(mark.entry.summary)
                    .offset(x: mark.left, y: CGFloat(mark.lane) * 19 + (height - lanesHeight) / 2)
                }
            }
            .frame(width: plotWidth, height: height, alignment: .topLeading)
        }
    }
}

private func x(_ date: Date, in period: DateInterval, width: CGFloat) -> CGFloat {
    min(1, max(0, date.timeIntervalSince(period.start) / period.duration)) * width
}

struct TimelineMark: Identifiable {
    let entry: TimelineEntry
    let left: CGFloat
    let width: CGFloat
    let hitWidth: CGFloat
    let lane: Int
    var id: UUID { entry.id }

    /// Reserve enough horizontal space to click short sessions and separate nearby marks vertically.
    static func layout(_ entries: [TimelineEntry], in period: DateInterval, width: CGFloat) -> [TimelineMark] {
        var laneEnds = [CGFloat]()
        return entries.sorted {
            if $0.interval.start == $1.interval.start { return $0.id.uuidString < $1.id.uuidString }
            return $0.interval.start < $1.interval.start
        }.map { entry in
            let start = x(entry.interval.start, in: period, width: width)
            let end = x(entry.interval.end, in: period, width: width)
            let markWidth = entry.isCompletion ? 10 : max(11, end - start)
            let hitWidth = max(14, markWidth)
            let left = min(width - hitWidth, max(0, (start + end - hitWidth) / 2))
            let lane = laneEnds.firstIndex(where: { $0 + 2 <= left }) ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(0) }
            laneEnds[lane] = left + hitWidth
            return TimelineMark(entry: entry, left: left, width: markWidth, hitWidth: hitWidth, lane: lane)
        }
    }
}
