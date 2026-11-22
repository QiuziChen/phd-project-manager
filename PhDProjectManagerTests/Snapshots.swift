import AppKit
import SwiftData
import SwiftUI
import Testing
@testable import PhDProjectManager

/// 把统计页和桌面面板渲染成 PNG 以便目测布局。仅在设置了 SNAPSHOT_DIR 时运行：
///   TEST_RUNNER_SNAPSHOT_DIR=/path xcodebuild test ... -only-testing:PhDProjectManagerTests/Snapshots
@MainActor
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
            // 模拟壁纸 + 毛玻璃底（真实面板用 NSVisualEffectView，ImageRenderer 画不出来）
            let view = DesktopPanelView()
                .environment(AppState.shared)
                .modelContainer(container)
                .frame(width: 340)
                .fixedSize()
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(scheme == .dark ? Color(white: 0.16).opacity(0.85) : Color(white: 0.97).opacity(0.85))
                )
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
        let specs: [(String, String, [(String, Int)])] = [
            ("博士论文", Palette.colors[0], [("文献综述", 180), ("第二章实验", 240), ("整理图表", 90)]),
            ("会议投稿", Palette.colors[1], [("改摘要", 60), ("补充实验", 180)]),
            ("助教", Palette.colors[2], [("批改作业", 120)]),
        ]
        var all: [TaskItem] = []
        for (i, (title, color, tasks)) in specs.enumerated() {
            let p = Project(title: title, colorHex: color, sortIndex: i)
            let m = Milestone(title: ["第二章初稿", "投稿截止", "期末"][i], sortIndex: 0)
            m.deadline = cal.date(byAdding: .day, value: [9, 2, 30][i], to: cal.startOfDay(for: Date()))
            context.insert(p); context.insert(m); m.project = p
            for (j, (t, est)) in tasks.enumerated() {
                let task = TaskItem(title: t, sortIndex: j, estimatedMinutes: est)
                context.insert(task); task.milestone = m
                all.append(task)
            }
        }
        // 文献综述：周一按时完成
        add(all[0], 0, 9, 3, .completed); all[0].completedAt = at(0, 12)
        // 第二章实验：周二计划，延长两次，周四完成（拖延）
        add(all[1], 1, 9, 2, .extended); add(all[1], 1, 14, 1, .extended, ext: true)
        add(all[1], 3, 9, 3, .completed, ext: true); all[1].completedAt = at(3, 12)
        // 改摘要：周二完成
        add(all[3], 1, 16, 1, .completed); all[3].completedAt = at(1, 16.5)
        // 补充实验：周三、周五
        add(all[4], 2, 10, 3, .extended); add(all[4], 4, 10, 2, .completed, ext: true); all[4].completedAt = at(4, 12)
        // 批改作业：周五按时
        add(all[5], 4, 14, 2, .completed); all[5].completedAt = at(4, 15.5)
        // 整理图表：周六计划未确认，计划完成时间已过
        add(all[2], 5, 10, 1.5, .planned)
        // 今天：一个进行中、一个稍后
        let reading = TaskItem(title: "精读 Smith 2024", sortIndex: 9, estimatedMinutes: 120)
        context.insert(reading); reading.milestone = all[0].milestone
        let nowSlot = Date().roundedUp(toMinutes: 15).addingTimeInterval(-30 * 60)
        for (offset, hours) in [(0.0, 1.5), (2.5, 1.0)] {
            let b = TimeBlock(start: nowSlot.addingTimeInterval(offset * 3600),
                              end: nowSlot.addingTimeInterval((offset + hours) * 3600))
            context.insert(b); b.task = reading
        }
        // 上周的回顾笔记
        let lastWeek = StatsPeriod.week.interval(containing: at(-3, 12))
        ReviewNoteStore.save("✅ 做得好的：文献综述按计划推进\n⚠️ 遇到的问题：实验环境配置花了一整天\n🎯 下周重点：第二章实验",
                             for: .week, in: lastWeek, context: context)
        try? context.save()
    }
}
