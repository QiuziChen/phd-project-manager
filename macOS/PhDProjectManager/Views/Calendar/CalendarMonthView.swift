import SwiftUI
import SwiftData

/// Full local weeks intersecting the month. Days and events use half-open intervals.
struct CalendarMonth {
    let calendar: Calendar
    let month: DateInterval
    let days: [Date]
    let end: Date
    var rows: Int { days.count / 7 }

    init(containing anchor: Date, calendar: Calendar = .app) {
        self.calendar = calendar
        month = StatsPeriod.month.interval(containing: anchor, calendar: calendar)
        let first = calendar.startOfWeek(for: month.start)
        let count = ((calendar.daysBetween(first, month.end) + 6) / 7) * 7
        days = (0..<count).map { calendar.date(byAdding: .day, value: $0, to: first)! }
        end = calendar.date(byAdding: .day, value: count, to: first)!
    }

    /// Split only the visible portion, including events that began before the first cell.
    func eventsByDay(_ blocks: [TimeBlock]) -> [[TimeBlock]] {
        var result = Array(repeating: [TimeBlock](), count: days.count)
        for block in blocks where block.status != .cancelled && block.start < block.end &&
            block.end > days[0] && block.start < end {
            var index = calendar.daysBetween(days[0], max(days[0], block.start))
            while index < days.count, days[index] < block.end {
                result[index].append(block)
                index += 1
            }
        }
        return result
    }
}

struct CalendarMonthView: View {
    let grid: CalendarMonth
    let onNew: (Date, TaskItem?) -> Void
    let onEdit: (TimeBlock) -> Void
    let onUnschedule: (TimeBlock) -> Void

    @Environment(AppState.self) private var appState
    @Query private var blocks: [TimeBlock]

    init(anchor: Date, calendar: Calendar, onNew: @escaping (Date, TaskItem?) -> Void,
         onEdit: @escaping (TimeBlock) -> Void, onUnschedule: @escaping (TimeBlock) -> Void) {
        grid = CalendarMonth(containing: anchor, calendar: calendar)
        self.onNew = onNew
        self.onEdit = onEdit
        self.onUnschedule = onUnschedule
        let first = grid.days[0], end = grid.end
        _blocks = Query(filter: #Predicate<TimeBlock> {
            $0.statusRaw != "cancelled" && $0.start < end && $0.end > first
        }, sort: [SortDescriptor(\TimeBlock.start), SortDescriptor(\TimeBlock.end)])
    }

    var body: some View {
        let events = grid.eventsByDay(blocks)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(Fmt.weekday(grid.days[i]))
                        .font(.appSubheadline.weight(.semibold))
                        .foregroundStyle(grid.calendar.isDateInWeekend(grid.days[i]) ? .secondary : .primary)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 36)
            GeometryReader { geo in
                let width = geo.size.width / 7
                let height = geo.size.height / CGFloat(grid.rows)
                let metrics = MonthCellMetrics(width: width, height: height, scale: TextSize.current.scale)
                VStack(spacing: 0) {
                    ForEach(0..<grid.rows, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { column in
                                let index = row * 7 + column
                                let day = grid.days[index]
                                MonthCell(day: day, events: events[index], metrics: metrics,
                                          today: Calendar.app.isDate(day, inSameDayAs: appState.now),
                                          outside: day < grid.month.start || day >= grid.month.end,
                                          weekend: grid.calendar.isDateInWeekend(day), onNew: onNew, onEdit: onEdit,
                                          onUnschedule: onUnschedule)
                                    .frame(width: width, height: height)
                                    .id(day)
                            }
                        }
                    }
                }
                .overlay(alignment: .trailing) { Color(nsColor: .separatorColor).frame(width: 1) }
                .overlay(alignment: .bottom) { Color(nsColor: .separatorColor).frame(height: 1) }
            }
        }
        .padding(.bottom, 10)
    }
}

struct MonthCellMetrics {
    let width: CGFloat
    let height: CGFloat
    let scale: CGFloat

    var labelHeight: CGFloat { height < 108 ? 22 : 26 }
    var eventHeight: CGFloat { max(20, (scale * (height < 115 ? 18 : 20)).rounded()) }
    var capacity: Int { max(1, min(4, Int((height - labelHeight - 8) / (eventHeight + 3)))) }
    var showsTime: Bool { width >= 95 * scale }
    var showsStatus: Bool { width >= 119 * scale }

    func visibleCount(_ count: Int) -> Int {
        count > capacity ? capacity - 1 : count
    }
}

private struct MonthCell: View {
    let day: Date
    let events: [TimeBlock]
    let metrics: MonthCellMetrics
    let today: Bool
    let outside: Bool
    let weekend: Bool
    let onNew: (Date, TaskItem?) -> Void
    let onEdit: (TimeBlock) -> Void
    let onUnschedule: (TimeBlock) -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false
    @State private var dropTarget = false
    @State private var showDetails = false
    @State private var selected: TimeBlock?

    private var background: Color {
        if today { return .accentColor.opacity(0.075) }
        if outside { return .secondary.opacity(0.075) }
        return weekend ? .secondary.opacity(0.04) : .clear
    }

    var body: some View {
        let visible = metrics.visibleCount(events.count)
        VStack(alignment: .leading, spacing: 3) {
            header
            ForEach(events.prefix(visible)) { block in
                entry(block)
            }
            if events.count > visible {
                Button(visible == 0 ? L10n.text("\(events.count) events") : L10n.text("\(events.count - visible) more")) { open() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .font(.appCaption.weight(.semibold))
                    .padding(.leading, 4)
                    .frame(height: metrics.eventHeight)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, metrics.width < 140 ? 4 : 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Rectangle().fill(background)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { onNew(day, nil) }
        }
        .overlay(alignment: .top) { Color(nsColor: .separatorColor).frame(height: 1) }
        .overlay(alignment: .leading) { Color(nsColor: .separatorColor).frame(width: 1) }
        .overlay { if dropTarget { Rectangle().strokeBorder(Color.accentColor, lineWidth: 2) } }
        .onHover { hovered = $0 }
        .dropDestination(for: String.self) { items, _ in
            guard let task = TaskDrag.task(from: items, in: context) else { return false }
            onNew(day, task)
            return true
        } isTargeted: { dropTarget = $0 }
        .popover(isPresented: $showDetails) {
            if let selected {
                BlockPopover(block: selected, onUnschedule: onUnschedule, onEdit: onEdit) { showDetails = false }
            } else {
                dayDetails
            }
        }
    }

    private func open(_ block: TimeBlock? = nil) {
        selected = block
        showDetails = true
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button { open() } label: {
                Text(outside && Calendar.app.component(.day, from: day) == 1 && metrics.width > 85 ? Fmt.monthDay(day) : Fmt.dayNumber(day))
                    .font(.app(size: 13, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .foregroundStyle(today ? Color.white : outside ? .secondary.opacity(0.7) : weekend ? .secondary : .primary)
                    .frame(minWidth: metrics.labelHeight, minHeight: metrics.labelHeight)
                    .background(today ? Color.accentColor : .clear, in: Capsule())
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Fmt.fullDay(day))
            if today && metrics.width >= 112 {
                Text("Today").font(.appCaption).foregroundStyle(Color.accentColor).lineLimit(1)
            }
            Spacer(minLength: 0)
            if hovered {
                Button("New Event", systemImage: "plus") { onNew(day, nil) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .font(.appCaption)
                    .foregroundStyle(Color.accentColor)
                    .padding(.trailing, 3)
            }
        }
        .frame(height: metrics.labelHeight)
    }

    private func entry(_ block: TimeBlock) -> some View {
        let color = Palette.color(block.colorHex)
        let time = Fmt.time(max(day, block.start))
        let description = block.displayTitle + " · " + Fmt.range(block.start, block.end)
        return Button { open(block) } label: {
            HStack(spacing: 4) {
                color.frame(width: 3)
                if metrics.showsTime {
                    Text(time).font(.app(size: 10).monospacedDigit()).fixedSize()
                }
                Text(block.task?.displayTitle ?? block.displayTitle)
                    .font(.appCaption.weight(.medium))
                    .strikethrough(block.status == .skipped)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if metrics.showsStatus {
                    if block.isAwaiting(at: appState.now) {
                        Image(systemName: "clock").foregroundStyle(.orange)
                    } else if block.workInterval != nil {
                        Image(systemName: "checkmark").foregroundStyle(.green)
                    }
                }
            }
            .font(.app(size: 10, weight: .semibold))
            .lineLimit(1)
            .padding(.trailing, 4)
            .frame(height: metrics.eventHeight)
            .foregroundStyle(color.mix(with: scheme == .dark ? .white : .black, by: scheme == .dark ? 0.54 : 0.4))
            .background(color.opacity(scheme == .dark ? 0.23 : 0.13))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(description)
        .accessibilityLabel(description)
    }

    private var dayDetails: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Fmt.day(day)).font(.appHeadline)
            if events.isEmpty {
                Text("No events on this day.").font(.appCallout).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(events) { block in
                            Button { open(block) } label: {
                                HStack(spacing: 10) {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(Palette.color(block.colorHex))
                                        .frame(width: 4, height: 36)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(block.displayTitle).font(.appSubheadline.weight(.semibold)).lineLimit(1)
                                        Text(Fmt.range(block.start, block.end)).font(.appFootnote).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                    BlockStatusLabel(block: block, now: appState.now)
                                }
                                .frame(height: 56)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: min(336, CGFloat(events.count) * 56))
            }
            Button("New Event", systemImage: "plus") {
                showDetails = false
                onNew(day, nil)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
        .frame(width: 375)
    }
}
