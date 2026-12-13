import AppKit
import SwiftData
import SwiftUI
import Testing
@testable import PhDProjectManager

/// Render PNGs when SNAPSHOT_DIR is set.
///   TEST_RUNNER_SNAPSHOT_DIR=/path xcodebuild test ... -only-testing:PhDProjectManagerTests/Snapshots
@MainActor
@Suite(.serialized)
struct Snapshots {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] != nil))
    func renderStatsPage() throws {
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]!)
        let container = try Persistence.makeInMemoryContainer()
        seed(container.mainContext)

        for (name, scheme, appearance) in [("light", ColorScheme.light, NSAppearance.Name.aqua),
                                           ("dark", .dark, .darkAqua)] {
            let view = StatsView(scrolls: false)
                .environment(AppState.shared)
                .modelContainer(container)
                .environment(\.colorScheme, scheme)
                .frame(width: 980)
                .fixedSize(horizontal: false, vertical: true)
                .background(scheme == .dark ? Color(white: 0.12) : Color.white)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            var image: NSImage?
            NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
                image = renderer.nsImage
            }
            try write(image, to: dir.appendingPathComponent("stats-\(name).png"))
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] != nil))
    func renderDesktopPanel() throws {
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]!)
        let container = try Persistence.makeInMemoryContainer()
        seed(container.mainContext)
        AppState.shared.now = Date()

        for (name, scheme, appearance) in [("light", ColorScheme.light, NSAppearance.Name.aqua),
                                           ("dark", .dark, .darkAqua)] {
            // Simulate the wallpaper and material for ImageRenderer.
            let view = HStack(spacing: DesktopWidget.gap) {
                ForEach(DesktopWidget.allCases, id: \.self) { kind in
                    let size = kind.size(in: CGRect(x: 0, y: 0, width: 1440, height: 900), unit: 170)
                    DesktopPanelView(kind: kind)
                        .frame(width: size.width, height: size.height)
                        .background(scheme == .dark ? Color(white: 0.16) : Color(white: 0.97),
                                    in: RoundedRectangle(cornerRadius: 16))
                }
            }
                .environment(AppState.shared)
                .modelContainer(container)
                .padding(30)
                .background(LinearGradient(colors: [.indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing))
                .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            var image: NSImage?
            NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
                image = renderer.nsImage
            }
            try write(image, to: dir.appendingPathComponent("panel-\(name).png"))
        }
    }

    @Test func menuBarAppReopensItsMainWindow() throws {
        try #require(Persistence.isRunningTests)
        #expect(Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true)
        let state = AppState()
        state.selection = .calendar
        state.bringToFront()
        let window = try #require(NSApp.windows.first { $0.identifier?.rawValue == "main" })
        defer { window.close() }
        #expect(window.isVisible)
        #expect(window.collectionBehavior.contains(.fullScreenPrimary))
        #expect(window.accessibilityFullScreenButton() != nil)
        window.close()
        #expect(!window.isVisible)
        state.bringToFront()
        #expect(window.isVisible)
    }

    @Test func durationMenusKeepTheirFramesWhenTheSelectionChanges() throws {
        func menuFrames(for minutes: Int, language: AppLanguage) throws -> [NSRect] {
            var hour: CGRect?
            var minute: CGRect?
            let picker = DurationPicker(minutes: .constant(minutes),
                                        reportHoursFrame: { hour = $0 },
                                        reportMinutesFrame: { minute = $0 })
            let host = NSHostingView(rootView: picker.environment(\.locale, language.locale))
            let size = host.fittingSize
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            window.contentView = host
            window.orderFrontRegardless()
            defer { window.orderOut(nil) }
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let frames = [try #require(hour), try #require(minute)]
            #expect(frames[0].width > 0 && frames[0].maxX <= frames[1].minX)
            #expect(frames[1].width > 0)
            return frames
        }

        for language in AppLanguage.allCases {
            let initial = try menuFrames(for: 105, language: language)
            for minutes in [120, 15, 97, 23 * 60 + 45, 24 * 60] {
                let updated = try menuFrames(for: minutes, language: language)
                #expect(updated == initial, "Picker geometry changed at \(minutes) minutes (\(language))")
            }
        }
        func size(for minutes: Int) -> NSSize {
            NSHostingView(rootView: DurationPicker(minutes: .constant(minutes))).fittingSize
        }
        #expect(size(for: 24 * 60) == size(for: 105))
    }

    @Test func sidebarNavigationKeepsWindowLayout() async throws {
        try #require(Persistence.isRunningTests)
        let state = AppState()
        let context = Persistence.container.mainContext
        let project = Project(title: "Layout test", colorHex: Palette.colors[0], sortIndex: 0)
        context.insert(project)
        try context.save()
        defer { context.delete(project); try? context.save() }
        state.bringToFront()
        let window = try #require(NSApp.windows.first { $0.identifier?.rawValue == "main" && $0.isVisible })
        defer { window.close() }
        func splitView(in view: NSView) -> NSSplitView? {
            if let split = view as? NSSplitView { return split }
            return view.subviews.lazy.compactMap { splitView(in: $0) }.first
        }
        let root = try #require(window.contentView)
        for width in [1180, 960] {
            window.setContentSize(NSSize(width: width, height: 700))
            try await Task.sleep(for: .milliseconds(350))
            let split = try #require(splitView(in: root))
            let sidebar = try #require(split.arrangedSubviews.first)
            let close = try #require(window.standardWindowButton(.closeButton))
            func geometry() -> [NSRect] {
                [window.frame, window.contentLayoutRect, sidebar.convert(sidebar.bounds, to: nil), close.convert(close.bounds, to: nil)]
            }
            let initial = geometry()
            for page: SidebarItem in [.calendar, .timeline, .stats, .project(project.persistentModelID), .today] {
                state.selection = page
                var changed: [NSRect]?
                for _ in 0..<24 {
                    try await Task.sleep(for: .milliseconds(16))
                    let current = geometry()
                    if current != initial { changed = current }
                }
                #expect(changed == nil, "Width \(width), page \(page), initial \(initial), changed \(String(describing: changed))")
            }
        }
    }

    /// Capture the real main window (AppKit controls included) for each page.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] != nil))
    func renderMainWindow() async throws {
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]!)
        let context = Persistence.container.mainContext
        if try context.fetchCount(FetchDescriptor<Project>()) == 0 { seed(context) }
        let state = AppState.shared
        state.now = Date()
        // Other tests create their own AppState and main window; capture only the shared one.
        NSApp.windows.filter { $0.identifier?.rawValue == "main" }.forEach { $0.close() }
        state.bringToFront()
        let window = try #require(NSApp.windows.first { $0.identifier?.rawValue == "main" && $0.isVisible })
        window.setContentSize(NSSize(width: 1180, height: 760))
        let project = try #require(try context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.sortIndex)])).first)
        let pages: [(String, SidebarItem)] = [("today", .today), ("calendar", .calendar),
                                              ("month", .calendar), ("timeline", .timeline),
                                              ("stats", .stats), ("project", .project(project.persistentModelID))]
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            window.appearance = NSAppearance(named: appearance)
            for (page, selection) in pages {
                state.calendar.isMonth = page == "month"
                state.selection = selection
                try await Task.sleep(nanoseconds: 700_000_000)
                let view = try #require(window.contentView?.superview ?? window.contentView)
                view.layoutSubtreeIfNeeded()
                let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: rep)
                let png = try #require(rep.representation(using: .png, properties: [:]))
                try png.write(to: dir.appendingPathComponent("main-\(page)-\(name).png"))
            }
        }
        // A tall window: the calendar should show more hours, not stretch ten of them.
        window.appearance = NSAppearance(named: .darkAqua)
        window.setContentSize(NSSize(width: 1440, height: 1000))
        state.selection = .today
        try await Task.sleep(nanoseconds: 300_000_000)
        state.selection = .calendar
        try await Task.sleep(nanoseconds: 900_000_000)
        let view = try #require(window.contentView?.superview ?? window.contentView)
        view.layoutSubtreeIfNeeded()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        try #require(rep.representation(using: .png, properties: [:]))
            .write(to: dir.appendingPathComponent("main-calendar-tall-dark.png"))
        window.close()
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] != nil))
    func renderSettings() async throws {
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]!)
        let root = SettingsView().environment(AppState.shared).modelContainer(Persistence.container)
        let bounds = NSRect(x: 0, y: 0, width: 680, height: 540)
        let window = NSWindow(contentRect: bounds, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: root)
        host.frame = bounds
        window.contentView = host
        window.appearance = NSAppearance(named: .darkAqua)
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(nanoseconds: 700_000_000)
        let view = try #require(window.contentView?.superview ?? window.contentView)
        view.layoutSubtreeIfNeeded()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        try #require(rep.representation(using: .png, properties: [:])).write(to: dir.appendingPathComponent("settings-dark.png"))

        for language in AppLanguage.allCases {
            let content = StorageSettingsView()
                .environment(\.locale, language.locale)
                .font(.appBody)
            let panel = NSHostingView(rootView: content)
            panel.frame = bounds
            window.contentView = panel
            try await Task.sleep(for: .milliseconds(150))
            panel.layoutSubtreeIfNeeded()
            let image = try #require(panel.bitmapImageRepForCachingDisplay(in: panel.bounds))
            panel.cacheDisplay(in: panel.bounds, to: image)
            try #require(image.representation(using: .png, properties: [:]))
                .write(to: dir.appendingPathComponent("storage-\(language.rawValue).png"))
        }
    }

    private func write(_ image: NSImage?, to url: URL) throws {
        let tiff = try #require(image?.tiffRepresentation)
        let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        try png.write(to: url)
    }

    private func seed(_ context: ModelContext) {
        let cal = Calendar.app
        let weekStart = cal.startOfWeek(for: Date())
        func at(_ day: Int, _ hour: Double) -> Date {
            cal.date(byAdding: .day, value: day, to: weekStart)!.addingTimeInterval(hour * 3600)
        }
        func add(_ task: TaskItem, _ day: Int, _ hour: Double, _ hours: Double, _ status: BlockStatus, ext: Bool = false) {
            let b = TimeBlock(start: at(day, hour), end: at(day, hour + hours), isExtension: ext)
            context.insert(b)
            b.task = task
            b.status = status
        }
        let seminarStart = cal.date(byAdding: .day, value: -3, to: weekStart)!.addingTimeInterval(14 * 3600)
        let seminar = TimeBlock(start: seminarStart, end: seminarStart.addingTimeInterval(3600))
        seminar.standaloneTitle = "Department seminar"
        seminar.status = .completed
        seminar.actualStart = seminar.start
        seminar.actualEnd = seminar.end
        context.insert(seminar)
        let specs: [(String, String, [(String, Int)])] = [
            ("Dissertation", Palette.colors[0], [("Literature review", 180), ("Chapter two experiments", 240), ("Prepare figures", 90)]),
            ("Conference submission", Palette.colors[1], [("Revise abstract", 60), ("Additional experiments", 180)]),
            ("Teaching", Palette.colors[2], [("Grade assignments", 120)]),
        ]
        var all: [TaskItem] = []
        for (i, (title, color, tasks)) in specs.enumerated() {
            let p = Project(title: title, abbreviation: ["PhD", "Conf", "TA"][i], colorHex: color, sortIndex: i)
            let m = Milestone(title: ["Chapter two draft", "Submission deadline", "Finals"][i], sortIndex: 0)
            m.deadline = cal.date(byAdding: .day, value: [9, 2, 30][i], to: cal.startOfDay(for: Date()))
            context.insert(p); context.insert(m); m.project = p
            for (j, (t, est)) in tasks.enumerated() {
                let task = TaskItem(title: t, sortIndex: j, estimatedMinutes: est)
                context.insert(task); task.milestone = m
                all.append(task)
            }
        }
        // Literature review completed on Monday.
        add(all[0], 0, 9, 3, .completed); all[0].completedAt = at(0, 12)
        // Tuesday's experiment was extended twice and completed on Thursday.
        add(all[1], 1, 9, 2, .extended); add(all[1], 1, 14, 1, .extended, ext: true)
        add(all[1], 3, 9, 3, .completed, ext: true); all[1].completedAt = at(3, 12)
        // Abstract completed on Tuesday.
        add(all[3], 1, 16, 1, .completed); all[3].completedAt = at(1, 16.5)
        // Additional experiments on Wednesday and Friday.
        add(all[4], 2, 10, 3, .extended); add(all[4], 4, 10, 2, .completed, ext: true); all[4].completedAt = at(4, 12)
        // Assignments graded on time on Friday.
        add(all[5], 4, 14, 2, .completed); all[5].completedAt = at(4, 15.5)
        // Saturday's figures are overdue and awaiting review.
        add(all[2], 5, 10, 1.5, .planned)
        // One current and one upcoming block.
        let reading = TaskItem(title: "Read Smith 2024", sortIndex: 9, estimatedMinutes: 120)
        context.insert(reading); reading.milestone = all[0].milestone
        let nowSlot = Date().roundedUp(toMinutes: 15).addingTimeInterval(-30 * 60)
        for (offset, hours) in [(0.0, 1.5), (2.5, 1.0)] {
            let b = TimeBlock(start: nowSlot.addingTimeInterval(offset * 3600),
                              end: nowSlot.addingTimeInterval((offset + hours) * 3600))
            context.insert(b); b.task = reading
        }
        // A project with several open tasks across two milestones.
        let grant = Project(title: "Grant proposal", abbreviation: "NSF", colorHex: Palette.colors[3], sortIndex: 3)
        context.insert(grant)
        for (mi, (mTitle, tasks)) in [("Aims page", ["Draft specific aims", "Collect preliminary data", "Advisor feedback"]),
                                      ("Budget", ["Equipment quotes", "Justification text"])].enumerated() {
            let m = Milestone(title: mTitle, sortIndex: mi)
            m.deadline = cal.date(byAdding: .day, value: mi == 0 ? 3 : 14, to: cal.startOfDay(for: Date()))
            context.insert(m); m.project = grant
            for (ti, title) in tasks.enumerated() {
                let t = TaskItem(title: title, sortIndex: ti)
                context.insert(t); t.milestone = m
                if mi == 0 && ti == 0 { t.completedAt = Date() }
                if mi == 0 && ti == 1 { t.manualDue = cal.date(byAdding: .day, value: 2, to: Date()) }
            }
        }
        // Last week's review note.
        let lastWeek = StatsPeriod.week.interval(containing: at(-3, 12))
        ReviewNoteStore.save("Highlights: Literature review on schedule\nChallenges: Experiment setup took a day\nNext week: Chapter two experiments",
                             for: .week, in: lastWeek, context: context)
        try? context.save()
    }
}
