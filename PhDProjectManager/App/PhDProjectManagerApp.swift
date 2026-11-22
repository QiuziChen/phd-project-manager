import SwiftUI
import SwiftData

@main
struct PhDProjectManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState.shared

    init() {
        UserDefaults.standard.register(defaults: [
            Keys.reportHour: 18,
            Keys.reportMinute: 0,
        ])
    }

    var body: some Scene {
        Window("PhD 项目管理", id: "main") {
            RootView()
                .environment(appState)
                .frame(minWidth: 960, minHeight: 620)
        }
        .defaultSize(width: 1180, height: 760)
        .modelContainer(Persistence.container)
        .commands {
            CommandGroup(after: .newItem) {
                Button("每日汇报") { appState.showDailyReport = true }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
                .environment(appState)
        }
        .modelContainer(Persistence.container)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // 必须在启动完成前设置通知代理，才能接住"点击通知启动 App"的响应
        // 作为测试宿主时不登记通知，避免改动真实的提醒
        guard !Persistence.isRunningTests else { return }
        NotificationService.shared.configure()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { AppState.shared.openMainWindow?() }
        return true
    }
}

enum Keys {
    static let reportHour = "dailyReportHour"
    static let reportMinute = "dailyReportMinute"
}
