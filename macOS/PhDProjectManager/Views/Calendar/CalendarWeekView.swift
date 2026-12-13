import SwiftUI
import SwiftData

/// Keep the selected period and each view's tray while visiting other sidebar pages.
struct CalendarNavigation {
    private let defaults: UserDefaults
    private(set) var anchor = Calendar.app.startOfDay(for: Date())
    private var preferredMonthDay: Int?
    var firstWeekday: Int {
        didSet { defaults.set(firstWeekday, forKey: Keys.firstDayOfWeek) }
    }
    var isMonth = false
    private var weekTray = true
    private var monthTray = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.integer(forKey: Keys.firstDayOfWeek)
        firstWeekday = (1...7).contains(saved) ? saved : Calendar.app.firstWeekday
    }

    /// Keep the user's display setting separate from Monday-based reporting.
    var displayCalendar: Calendar {
        var calendar = Calendar.app
        calendar.locale = AppLanguage.current.locale
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    var showsTray: Bool {
        get { isMonth ? monthTray : weekTray }
        set {
            if isMonth { monthTray = newValue } else { weekTray = newValue }
        }
    }

    var weekStart: Date { displayCalendar.startOfWeek(for: anchor) }

    var title: String {
        let period = isMonth ? Fmt.monthYear(anchor) : Fmt.weekRange(starting: weekStart)
        return L10n.text("Calendar · \(period)")
    }

    mutating func select(_ date: Date) {
        anchor = displayCalendar.startOfDay(for: date)
        preferredMonthDay = nil
    }

    mutating func shift(_ direction: Int) {
        let calendar = displayCalendar
        guard isMonth else {
            if let next = calendar.date(byAdding: .weekOfYear, value: direction, to: anchor) { select(next) }
            return
        }
        // A short month clamps the selected date only until the preferred day exists again.
        let preferred = preferredMonthDay ?? calendar.component(.day, from: anchor)
        guard let start = calendar.dateInterval(of: .month, for: anchor)?.start,
              let target = calendar.date(byAdding: .month, value: direction, to: start),
              let length = calendar.range(of: .day, in: .month, for: target)?.count,
              let next = calendar.date(byAdding: .day, value: min(preferred, length) - 1, to: target) else { return }
        preferredMonthDay = preferred
        anchor = next
    }
}

struct CalendarWeekView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @State private var onlyUnscheduled = false
    @State private var showingDatePicker = false
    @State private var eventDraft: CalendarEventDraft?
    @AppStorage(Keys.calendarStartHour) private var startHour = 10
    @AppStorage(Keys.calendarEndHour) private var endHour = 20
    @AppStorage(Keys.calendarZoom) private var zoom = 1.0

    private var page: CalendarNavigation { appState.calendar }

    /// Hours that fill the visible area when the calendar opens; the rest of the day scrolls.
    private var viewport: Range<Int> {
        let start = min(max(0, startHour), 23)
        return start..<min(max(start + 1, endHour), 24)
    }

    var body: some View {
        @Bindable var state = appState
        HSplitView {
            if page.showsTray {
                TaskTrayView(onlyUnscheduled: $onlyUnscheduled,
                             onSchedule: page.isMonth ? { newEvent(task: $0) } : nil)
                    .frame(minWidth: 170, idealWidth: 200, maxWidth: 240)
            }
            Group {
                if page.isMonth {
                    CalendarMonthView(anchor: page.anchor, calendar: page.displayCalendar,
                                      onNew: { day, task in newEvent(on: day, task: task) },
                                      onEdit: editEvent, onUnschedule: removeEvent)
                } else {
                    WeekTimeline(weekStart: page.weekStart, editable: true, viewportHours: viewport, zoom: zoom,
                                 onUnschedule: removeEvent, onNewEvent: { start, end in
                                     eventDraft = CalendarEventDraft(start: start, end: end)
                                 }, onEditEvent: editEvent)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 2)
            .frame(minWidth: 0, maxWidth: .infinity)
        }
        .sheet(item: $eventDraft) { draft in
            CalendarEventEditor(draft: draft) { appState.calendar.select($0) }
        }
        .navigationTitle(page.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Picker("Calendar view", selection: $state.calendar.isMonth) {
                    Text("Week").tag(false)
                    Text("Month").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            ToolbarItem(placement: .primaryAction) {
                Button("New Event", systemImage: "plus") { newEvent() }
                    .help("Create a calendar event")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { appState.calendar.showsTray.toggle() } label: {
                    Label("Task Tray", systemImage: "sidebar.leading")
                }
                .help(page.showsTray ? L10n.text("Hide Task Tray") : L10n.text("Show Task Tray"))
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Go to Date", systemImage: "calendar") { showingDatePicker = true }
                    .labelStyle(.iconOnly)
                    .help("Go to Date")
                    .popover(isPresented: $showingDatePicker) {
                        DatePicker("Go to Date", selection: Binding(
                            get: { page.anchor },
                            set: { appState.calendar.select($0); showingDatePicker = false }
                        ), displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .padding()
                    }
                Button { appState.calendar.shift(-1) } label: {
                    Label(page.isMonth ? L10n.text("Previous Month") : L10n.text("Previous Week"), systemImage: "chevron.left")
                }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .help(page.isMonth ? L10n.text("Previous Month (⌘←)") : L10n.text("Previous Week (⌘←)"))
                Button("Today") { appState.calendar.select(Date()) }
                    .keyboardShortcut("t", modifiers: .command)
                    .help(page.isMonth ? L10n.text("This Month (⌘T)") : L10n.text("This Week (⌘T)"))
                Button { appState.calendar.shift(1) } label: {
                    Label(page.isMonth ? L10n.text("Next Month") : L10n.text("Next Week"), systemImage: "chevron.right")
                }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .help(page.isMonth ? L10n.text("Next Month (⌘→)") : L10n.text("Next Week (⌘→)"))
            }
            if !page.isMonth {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { zoom = max(0.6, zoom - 0.15) } label: {
                        Label("Zoom Out", systemImage: "minus.magnifyingglass")
                    }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(zoom <= 0.6)
                    .help("Show more hours (⌘−)")
                    Button { zoom = min(2.0, zoom + 0.15) } label: {
                        Label("Zoom In", systemImage: "plus.magnifyingglass")
                    }
                    .keyboardShortcut("=", modifiers: .command)
                    .disabled(zoom >= 2.0)
                    .help("Taller hours (⌘=)")
                }
            }
        }
    }

    private func editEvent(_ block: TimeBlock) {
        eventDraft = CalendarEventDraft(start: block.start, end: block.end, block: block)
    }

    private func removeEvent(_ block: TimeBlock) {
        guard block.isEditable else { return }
        let task = block.task
        Scheduler.unschedule(block, in: context)
        Scheduler.commit(context)
        guard let task else { return }
        if task.state() != .unscheduled { onlyUnscheduled = false }
        appState.calendar.showsTray = true
    }

    private func newEvent(on day: Date? = nil, task: TaskItem? = nil) {
        let now = Date()
        eventDraft = CalendarEventDraft(on: day ?? page.anchor, defaultHour: viewport.lowerBound,
                                        now: now, task: task)
    }
}

struct WeekTimeline: View {
    let weekStart: Date
    let editable: Bool
    /// Fixed hours filling the height (desktop widget).
    var visibleHours: Range<Int> = 0..<24
    /// Main calendar: the whole day scrolls, and these hours fill the visible area on open.
    var viewportHours: Range<Int>? = nil
    /// Hour-height multiplier for the main calendar (⌘− / ⌘=).
    var zoom: Double = 1.0
    var onUnschedule: ((TimeBlock) -> Void)? = nil
    var onNewEvent: ((Date, Date) -> Void)? = nil
    var onEditEvent: ((TimeBlock) -> Void)? = nil
    @State private var selection: EventGridSelection?
    @Environment(\.modelContext) private var context
    @Environment(AppState.self) private var appState
    @Query(filter: #Predicate<TimeBlock> { $0.statusRaw != "cancelled" }, sort: \TimeBlock.start)
    private var blocks: [TimeBlock]

    static let gridSpace = "weekTimeline"
    private let cal = Calendar.app

    private var compact: Bool { viewportHours == nil }
    private var timeColWidth: CGFloat { compact ? 40 : 52 }
    /// Hours laid out in the grid.
    private var hours: Range<Int> { compact ? visibleHours : 0..<24 }

    private var days: [Date] {
        (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: weekStart) }
    }

    private var todayIndex: Int? {
        days.firstIndex { cal.isDate($0, inSameDayAs: appState.now) }
    }

    var body: some View {
        VStack(spacing: compact ? 6 : 4) {
            dayHeader
            GeometryReader { geo in
                let colW = max(1, (geo.size.width - timeColWidth) / 7)
                if let viewport = viewportHours {
                    // 56 pt per hour on roomy windows (more of the day is visible); smaller only when needed
                    // to keep the opening hours on screen. Zoom scales either.
                    let fit = geo.size.height / CGFloat(max(1, viewport.count))
                    let hourHeight = max(24, min(fit, 56) * CGFloat(zoom))
                    ScrollViewReader { proxy in
                        ScrollView(.vertical) {
                            timeline(colW: colW, hourHeight: hourHeight)
                                .frame(height: hourHeight * 24)
                                .background(alignment: .topLeading) {
                                    VStack(spacing: 0) {
                                        ForEach(0..<24, id: \.self) { hour in
                                            Color.clear.frame(height: hourHeight).id(hour)
                                        }
                                    }
                                }
                        }
                        // Runs after layout (and again if the window resize changes the hour height),
                        // so the start hour lands at the top of the visible area.
                        .task(id: hourHeight) {
                            await Task.yield()
                            proxy.scrollTo(viewport.lowerBound, anchor: .top)
                        }
                    }
                } else {
                    timeline(colW: colW, hourHeight: max(1, geo.size.height) / CGFloat(max(1, visibleHours.count)))
                }
            }
        }
    }

    @ViewBuilder
    private func timeline(colW: CGFloat, hourHeight: CGFloat) -> some View {
        let grid = grid(colW: colW, hourHeight: hourHeight)
        if editable {
            grid.dropDestination(for: String.self) { items, location in
                handleDrop(items: items, location: location, colW: colW, hourHeight: hourHeight)
            }
        } else {
            grid
        }
    }

    private var dayHeader: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: timeColWidth)
            ForEach(days, id: \.self) { day in
                let today = cal.isDate(day, inSameDayAs: appState.now)
                Group {
                    if compact {
                        Text("\(Fmt.weekday(day)) \(Fmt.dayNumber(day))")
                            .font(.appCallout.weight(today ? .bold : .medium))
                            .foregroundStyle(today ? Color.accentColor : Color.secondary)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(today ? Color.accentColor.opacity(0.13) : .clear, in: Capsule())
                    } else {
                        HStack(spacing: 5) {
                            Text(Fmt.weekday(day))
                                .font(.appCallout.weight(.medium))
                                .foregroundStyle(today ? Color.accentColor : Color.secondary)
                            Text(Fmt.dayNumber(day))
                                .font(.app(size: 17, weight: .semibold).monospacedDigit())
                                .foregroundStyle(today ? Color.white : Color.primary)
                                .padding(.horizontal, 7)
                                .frame(minWidth: 30, minHeight: 26)
                                .background(today ? Color.accentColor : .clear, in: Capsule())
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: compact ? 22 : 36)
    }

    private func grid(colW: CGFloat, hourHeight: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            GridBackground(hourHeight: hourHeight, timeColWidth: timeColWidth, colW: colW, todayIndex: todayIndex,
                           hours: hours, weekendColumns: compact ? [] : days.enumerated().compactMap {
                               cal.isDateInWeekend($0.element) ? $0.offset : nil
                           })
                .allowsHitTesting(false)

            if let onNewEvent {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.gridSpace))
                        .onChanged { value in
                            selection = EventGridSelection(start: value.startLocation, end: value.location,
                                                           timeColumn: timeColWidth, dayWidth: colW, hourHeight: hourHeight)
                        }
                        .onEnded { value in
                            selection = nil
                            let range = EventGridSelection(start: value.startLocation, end: value.location,
                                                           timeColumn: timeColWidth, dayWidth: colW, hourHeight: hourHeight)
                            if let interval = range?.dates(inWeek: weekStart, calendar: cal) {
                                onNewEvent(interval.start, interval.end)
                            }
                        })
                if let selection {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.accentColor.opacity(0.24))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor))
                        .frame(width: max(1, colW - 2),
                               height: CGFloat(selection.endMinute - selection.startMinute) / 60 * hourHeight)
                        .offset(x: timeColWidth + CGFloat(selection.dayIndex) * colW + 1,
                                y: CGFloat(selection.startMinute) / 60 * hourHeight)
                        .allowsHitTesting(false)
                }
            }

            ForEach(layoutSegments()) { seg in
                let start = clockHour(seg.start)
                let end = cal.isDate(seg.start, inSameDayAs: seg.end) ? clockHour(seg.end) : 24
                let laneWidth = colW / CGFloat(seg.laneCount)
                CalendarBlockView(
                    segment: seg, width: max(1, laneWidth - 3),
                    height: max(2, CGFloat(end - start) * hourHeight - 1),
                    hourHeight: hourHeight, colW: colW, now: appState.now, editable: editable,
                    onUnschedule: onUnschedule, onEdit: onEditEvent,
                    onMove: { days, minutes in
                        Scheduler.move(seg.block, days: days, minutes: minutes)
                        Scheduler.commit(context)
                    },
                    onResize: { minutes in
                        Scheduler.resize(seg.block, deltaMinutes: minutes)
                        Scheduler.commit(context)
                    }
                )
                .offset(x: timeColWidth + CGFloat(seg.dayIndex) * colW + CGFloat(seg.lane) * laneWidth + 1,
                        y: (CGFloat(start) - CGFloat(hours.lowerBound)) * hourHeight)
            }

            if let todayIndex, hours.contains(Int(clockHour(appState.now))) {
                let y = (clockHour(appState.now) - CGFloat(hours.lowerBound)) * hourHeight
                Rectangle().fill(.red).frame(width: colW, height: compact ? 1 : 1.5)
                    .offset(x: timeColWidth + CGFloat(todayIndex) * colW, y: y)
                    .allowsHitTesting(false)
                if !compact {
                    Circle().fill(.red).frame(width: 8, height: 8)
                        .offset(x: timeColWidth + CGFloat(todayIndex) * colW - 4, y: y - 3.25)
                        .allowsHitTesting(false)
                    Text(Fmt.time(appState.now))
                        .font(.app(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(.red, in: Capsule())
                        .frame(width: timeColWidth - 4, alignment: .trailing)
                        .offset(y: y - 7)
                        .allowsHitTesting(false)
                }
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .coordinateSpace(name: Self.gridSpace)
    }

    private func clockHour(_ date: Date) -> CGFloat {
        let time = cal.dateComponents([.hour, .minute, .second], from: date)
        return CGFloat(time.hour ?? 0) + CGFloat(time.minute ?? 0) / 60 + CGFloat(time.second ?? 0) / 3600
    }

    private func layoutSegments() -> [BlockSegment] {
        var result: [BlockSegment] = []
        for (i, day) in days.enumerated() {
            let dayStart = cal.startOfDay(for: day)
            guard let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) else { continue }
            let segs: [BlockSegment] = blocks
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
            result += assignLanes(segs.sorted { $0.start < $1.start })
        }
        return result
    }

    /// Display overlapping blocks in separate lanes.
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

    private func handleDrop(items: [String], location: CGPoint, colW: CGFloat, hourHeight: CGFloat) -> Bool {
        guard let task = TaskDrag.task(from: items, in: context) else { return false }

        let dayIndex = min(6, max(0, Int((location.x - timeColWidth) / colW)))
        var minutes = hours.lowerBound * 60 + Int((location.y / hourHeight * 60 / 15).rounded(.down)) * 15
        minutes = min(max(0, minutes), 24 * 60 - 15)
        guard let day = cal.date(byAdding: .day, value: dayIndex, to: weekStart) else { return false }
        guard let start = cal.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) else { return false }

        guard Scheduler.schedule(task, start: start, end: start.addingTimeInterval(CalendarEventDraft.defaultDuration),
                                 in: context) != nil else { return false }
        Scheduler.commit(context)
        return true
    }
}

enum TaskDrag {
    static let prefix = "phdtask:"
    static func payload(for task: TaskItem) -> String { prefix + task.uid.uuidString }

    static func task(from items: [String], in context: ModelContext) -> TaskItem? {
        guard let raw = items.first, raw.hasPrefix(prefix),
              let uid = UUID(uuidString: String(raw.dropFirst(prefix.count))) else { return nil }
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.uid == uid })
        guard let task = try? context.fetch(descriptor).first, !task.isCompleted,
              task.project?.isArchived != true else { return nil }
        return task
    }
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

// MARK: - Background grid

private struct GridBackground: View {
    let hourHeight: CGFloat
    let timeColWidth: CGFloat
    let colW: CGFloat
    let todayIndex: Int?
    var hours: Range<Int> = 0..<24
    let weekendColumns: [Int]

    var body: some View {
        Canvas { ctx, size in
            for index in weekendColumns {
                let rect = CGRect(x: timeColWidth + CGFloat(index) * colW, y: 0, width: colW, height: size.height)
                ctx.fill(Path(rect), with: .color(Color.primary.opacity(0.025)))
            }
            if let t = todayIndex {
                let rect = CGRect(x: timeColWidth + CGFloat(t) * colW, y: 0, width: colW, height: size.height)
                ctx.fill(Path(rect), with: .color(Color.accentColor.opacity(0.05)))
            }
            for h in hours.lowerBound...hours.upperBound {
                let y = CGFloat(h - hours.lowerBound) * hourHeight
                var line = Path()
                line.move(to: CGPoint(x: timeColWidth, y: y))
                line.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(line, with: .color(Color.secondary.opacity(0.28)), lineWidth: 0.5)

                if h.isMultiple(of: hourHeight >= 36 ? 1 : (hourHeight < 25 ? 3 : 2)) {
                    let label = Text(String(format: "%02d:00", h))
                        .font(.app(size: 11))
                        .foregroundColor(.secondary)
                    ctx.draw(label, at: CGPoint(x: timeColWidth - 6, y: min(max(6, y), size.height - 6)), anchor: .trailing)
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
