import SwiftUI
import SwiftData

/// 周视图日历：左侧待排期任务，右侧时间轴。把任务拖到时间轴上生成时间块，
/// 拖动时间块可移动（可跨天），拖动底边可调整时长。
struct CalendarWeekView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState

    @Query(filter: #Predicate<TimeBlock> { $0.statusRaw != "cancelled" }, sort: \TimeBlock.start)
    private var blocks: [TimeBlock]

    @State private var weekStart: Date = Calendar.app.startOfWeek(for: Date())

    static let gridSpace = "calendarGrid"
    private let hourHeight: CGFloat = 52
    private let timeColWidth: CGFloat = 52
    private let cal = Calendar.app

    private var days: [Date] {
        (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: weekStart) }
    }

    private var todayIndex: Int? {
        days.firstIndex { cal.isDate($0, inSameDayAs: appState.now) }
    }

    var body: some View {
        HSplitView {
            TaskTrayView()
                .frame(minWidth: 220, idealWidth: 260, maxWidth: 380)

            VStack(spacing: 0) {
                toolbarRow
                dayHeaderRow
                Divider()
                GeometryReader { geo in
                    let colW = max(40, (geo.size.width - timeColWidth) / 7)
                    ScrollViewReader { proxy in
                        ScrollView(.vertical) {
                            grid(colW: colW, width: geo.size.width)
                        }
                        .onAppear { proxy.scrollTo("hour-7", anchor: .top) }
                    }
                }
            }
            .frame(minWidth: 520)
        }
        .navigationTitle("日历")
    }

    // MARK: - 头部

    private var toolbarRow: some View {
        HStack(spacing: 8) {
            Button { shiftWeek(-1) } label: { Image(systemName: "chevron.left") }
            Button("本周") { weekStart = cal.startOfWeek(for: Date()) }
            Button { shiftWeek(1) } label: { Image(systemName: "chevron.right") }
            Text(weekTitle)
                .font(.title3.bold())
                .padding(.leading, 6)
            Spacer()
            Text("拖动时间块移动 · 拖底边调整时长 · 点击查看")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var dayHeaderRow: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: timeColWidth, height: 1)
            ForEach(days, id: \.self) { day in
                let isToday = cal.isDate(day, inSameDayAs: appState.now)
                VStack(spacing: 2) {
                    Text(Fmt.weekday(day))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(Fmt.dayNumber(day))
                        .font(.system(size: 17, weight: isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? Color.accentColor : Color.primary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.bottom, 6)
    }

    private var weekTitle: String {
        guard let last = days.last, let first = days.first else { return "" }
        return "\(Fmt.monthDay(first)) – \(Fmt.monthDay(last))"
    }

    private func shiftWeek(_ delta: Int) {
        weekStart = cal.date(byAdding: .day, value: 7 * delta, to: weekStart) ?? weekStart
    }

    // MARK: - 网格

    private func grid(colW: CGFloat, width: CGFloat) -> some View {
        let segments = layoutSegments()
        return ZStack(alignment: .topLeading) {
            GridBackground(hourHeight: hourHeight, timeColWidth: timeColWidth, colW: colW, todayIndex: todayIndex)
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { h in
                    Color.clear.frame(height: hourHeight).id("hour-\(h)")
                }
            }
            .allowsHitTesting(false)

            ForEach(segments) { seg in
                let rect = self.blockRect(for: seg, colW: colW)
                CalendarBlockView(
                    segment: seg,
                    width: rect.width,
                    height: rect.height,
                    hourHeight: hourHeight,
                    colW: colW,
                    now: appState.now,
                    onMove: { d, m in
                        Scheduler.move(seg.block, days: d, minutes: m)
                        Scheduler.commit(context)
                    },
                    onResize: { m in
                        Scheduler.resize(seg.block, deltaMinutes: m)
                        Scheduler.commit(context)
                    }
                )
                .padding(.leading, rect.minX)
                .padding(.top, rect.minY)
            }

            if let todayIndex {
                nowLine(dayIndex: todayIndex, colW: colW)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: width, height: hourHeight * 24, alignment: .topLeading)
        .contentShape(Rectangle())
        .coordinateSpace(name: Self.gridSpace)
        .dropDestination(for: String.self) { items, location in
            handleDrop(items: items, location: location, colW: colW)
        }
    }

    private func blockRect(for seg: BlockSegment, colW: CGFloat) -> CGRect {
        let dayStart = cal.startOfDay(for: seg.start)
        let y = CGFloat(seg.start.timeIntervalSince(dayStart) / 3600) * hourHeight
        let h = max(18, CGFloat(seg.end.timeIntervalSince(seg.start) / 3600) * hourHeight - 2)
        let laneW = colW / CGFloat(seg.laneCount)
        let x = timeColWidth + CGFloat(seg.dayIndex) * colW + CGFloat(seg.lane) * laneW + 2
        return CGRect(x: x, y: y + 1, width: max(12, laneW - 4), height: h)
    }

    private func nowLine(dayIndex: Int, colW: CGFloat) -> some View {
        let now = appState.now
        let y = CGFloat(now.timeIntervalSince(cal.startOfDay(for: now)) / 3600) * hourHeight
        let x = timeColWidth + CGFloat(dayIndex) * colW
        return ZStack(alignment: .leading) {
            Rectangle()
                .fill(Color.red)
                .frame(width: colW, height: 1.5)
            Circle()
                .fill(Color.red)
                .frame(width: 7, height: 7)
                .offset(x: -3.5)
        }
        .offset(x: x, y: y - 0.75)
    }

    // MARK: - 布局

    private func layoutSegments() -> [BlockSegment] {
        var result: [BlockSegment] = []
        for (i, day) in days.enumerated() {
            let dayStart = cal.startOfDay(for: day)
            guard let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) else { continue }
            let segs = blocks
                .filter { $0.start < dayEnd && $0.end > dayStart }
                .map { b in
                    BlockSegment(
                        block: b,
                        dayIndex: i,
                        start: max(b.start, dayStart),
                        end: min(b.end, dayEnd),
                        isHead: b.start >= dayStart,
                        isTail: b.end <= dayEnd
                    )
                }
                .sorted { $0.start < $1.start }
            result += assignLanes(segs)
        }
        return result
    }

    /// 重叠的时间块并排显示
    private func assignLanes(_ segs: [BlockSegment]) -> [BlockSegment] {
        var output: [BlockSegment] = []
        var cluster: [BlockSegment] = []
        var laneEnds: [Date] = []
        var clusterEnd = Date.distantPast

        func flush() {
            let count = max(1, laneEnds.count)
            for var s in cluster {
                s.laneCount = count
                output.append(s)
            }
            cluster.removeAll()
            laneEnds.removeAll()
        }

        for var seg in segs {
            if !cluster.isEmpty && seg.start >= clusterEnd {
                flush()
                clusterEnd = .distantPast
            }
            if let idx = laneEnds.firstIndex(where: { $0 <= seg.start }) {
                seg.lane = idx
                laneEnds[idx] = seg.end
            } else {
                seg.lane = laneEnds.count
                laneEnds.append(seg.end)
            }
            cluster.append(seg)
            clusterEnd = max(clusterEnd, seg.end)
        }
        flush()
        return output
    }

    // MARK: - 拖放

    private func handleDrop(items: [String], location: CGPoint, colW: CGFloat) -> Bool {
        guard let raw = items.first, raw.hasPrefix(TaskDrag.prefix),
              let uid = UUID(uuidString: String(raw.dropFirst(TaskDrag.prefix.count)))
        else { return false }

        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.uid == uid })
        guard let task = try? context.fetch(descriptor).first, !task.isCompleted else { return false }

        let dayIndex = min(6, max(0, Int((location.x - timeColWidth) / colW)))
        var minutes = Int((location.y / hourHeight * 60 / 15).rounded(.down)) * 15
        minutes = min(max(0, minutes), 24 * 60 - 15)
        guard let day = cal.date(byAdding: .day, value: dayIndex, to: weekStart) else { return false }
        let start = cal.startOfDay(for: day).addingTimeInterval(Double(minutes) * 60)

        Scheduler.schedule(task, start: start, minutes: task.suggestedBlockMinutes, in: context)
        Scheduler.commit(context)
        return true
    }
}

enum TaskDrag {
    static let prefix = "phdtask:"
    static func payload(for task: TaskItem) -> String { prefix + task.uid.uuidString }
}

struct BlockSegment: Identifiable {
    let block: TimeBlock
    let dayIndex: Int
    let start: Date
    let end: Date
    let isHead: Bool
    let isTail: Bool
    var lane = 0
    var laneCount = 1

    var id: String { "\(block.uid.uuidString)-\(dayIndex)" }
}

// MARK: - 背景网格

private struct GridBackground: View {
    let hourHeight: CGFloat
    let timeColWidth: CGFloat
    let colW: CGFloat
    let todayIndex: Int?

    var body: some View {
        Canvas { ctx, size in
            if let t = todayIndex {
                let rect = CGRect(x: timeColWidth + CGFloat(t) * colW, y: 0, width: colW, height: size.height)
                ctx.fill(Path(rect), with: .color(Color.accentColor.opacity(0.05)))
            }
            for h in 0...24 {
                let y = CGFloat(h) * hourHeight
                var line = Path()
                line.move(to: CGPoint(x: timeColWidth, y: y))
                line.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(line, with: .color(Color.secondary.opacity(0.28)), lineWidth: 0.5)

                if h < 24 {
                    var half = Path()
                    half.move(to: CGPoint(x: timeColWidth, y: y + hourHeight / 2))
                    half.addLine(to: CGPoint(x: size.width, y: y + hourHeight / 2))
                    ctx.stroke(half, with: .color(Color.secondary.opacity(0.12)), style: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                }
                if h > 0 && h < 24 {
                    let label = Text(String(format: "%02d:00", h))
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                    ctx.draw(label, at: CGPoint(x: timeColWidth - 6, y: y), anchor: .trailing)
                }
            }
            for d in 0...7 {
                let x = timeColWidth + CGFloat(d) * colW
                var line = Path()
                line.move(to: CGPoint(x: x, y: 0))
                line.addLine(to: CGPoint(x: x, y: size.height))
                ctx.stroke(line, with: .color(Color.secondary.opacity(0.22)), lineWidth: 0.5)
            }
        }
    }
}
