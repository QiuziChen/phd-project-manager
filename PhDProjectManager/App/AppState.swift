import SwiftUI
import AppKit
import SwiftData
import Observation

enum SidebarItem: Hashable {
    case today
    case calendar
    case project(PersistentIdentifier)
}

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    var selection: SidebarItem? = .today
    /// 需要用户确认的时间块（来自通知点击或应用内操作）
    var confirmingBlock: TimeBlock?
    var showDailyReport = false
    /// 每 30 秒刷新一次，用于驱动"待确认"等随时间变化的状态
    var now = Date()

    @ObservationIgnored var openMainWindow: (() -> Void)?

    func bringToFront() {
        NSApp.activate(ignoringOtherApps: true)
        openMainWindow?()
    }
}

enum Persistence {
    @MainActor static let container: ModelContainer = {
        let schema = Schema([Project.self, Milestone.self, TaskItem.self, TimeBlock.self])
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhDProjectManager", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let config = ModelConfiguration(schema: schema, url: dir.appendingPathComponent("data.store"))
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("无法打开数据库：\(error)")
        }
    }()
}
