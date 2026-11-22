import SwiftUI
import SwiftData

@main
struct PhDProjectManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState.shared
    @AppStorage(Keys.panelEnabled) private var panelEnabled = true

    init() {
        UserDefaults.standard.register(defaults: [
            Keys.reportHour: 18,
            Keys.reportMinute: 0,
            Keys.panelEnabled: true,
            Keys.panelShowToday: true,
            Keys.panelShowWeek: true,
            Keys.panelShowProjects: true,
            Keys.panelCorner: PanelCorner.topRight.rawValue,
            Keys.panelOffsetX: Double(PanelPlacement.margin),
            Keys.panelOffsetY: Double(PanelPlacement.margin),
            Keys.panelLayer: PanelLayer.aboveIcons.rawValue,
            Keys.panelOpacity: 0.85,
            Keys.panelWidth: 340.0,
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
                Toggle("显示桌面面板", isOn: $panelEnabled)
                    .keyboardShortcut("d", modifiers: [.command, .shift])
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !Persistence.isRunningTests else { return }
        DesktopPanelController.shared.start()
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

    // 桌面面板
    static let panelEnabled = "desktopPanelEnabled"
    static let panelShowToday = "desktopPanelShowToday"
    static let panelShowWeek = "desktopPanelShowWeek"
    static let panelShowProjects = "desktopPanelShowProjects"
    static let panelCorner = "desktopPanelCorner"
    static let panelOffsetX = "desktopPanelOffsetX"
    static let panelOffsetY = "desktopPanelOffsetY"
    static let panelScreen = "desktopPanelScreen"
    static let panelLayer = "desktopPanelLayer"
    static let panelOpacity = "desktopPanelOpacity"
    static let panelWidth = "desktopPanelWidth"
}
