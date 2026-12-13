import SwiftData
import SwiftUI

@main
struct PhDProjectManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState.shared
    @AppStorage(Keys.panelEnabled) private var panelEnabled = true
    @AppStorage(Keys.panelShowWeek) private var showWeek = true
    @AppStorage(Keys.panelShowToday) private var showToday = true
    @AppStorage(Keys.panelShowProjects) private var showProjects = true

    init() {
        UserDefaults.standard.register(defaults: [
            Keys.reportHour: 18,
            Keys.reportMinute: 0,
            Keys.appAppearance: AppAppearance.dark.rawValue,
            Keys.textSize: TextSize.large.rawValue,
            Keys.calendarZoom: 1.0,
            Keys.calendarStartHour: 10,
            Keys.calendarEndHour: 20,
            Keys.panelEnabled: true,
            Keys.panelShowWeek: true,
            Keys.panelShowToday: true,
            Keys.panelShowProjects: true,
            Keys.widgetAppearance: WidgetAppearance.system.rawValue,
            Keys.panelLayer: PanelLayer.aboveIcons.rawValue,
            Keys.panelOpacity: 0.85,
            Keys.smallWidgetSize: DesktopWidget.defaultUnit,
        ])
    }

    var body: some Scene {
        MenuBarExtra {
            Button("Open Main Window") { appState.bringToFront() }
            Button("Toggle Full Screen") { appState.toggleMainWindowFullScreen() }
            Button("Daily Report") {
                appState.showDailyReport = true
                appState.bringToFront()
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            Divider()
            Toggle("Show Desktop Widgets", isOn: $panelEnabled)
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Toggle("Week", isOn: $showWeek).disabled(!panelEnabled)
            Toggle("Today", isOn: $showToday).disabled(!panelEnabled)
            Toggle("Projects", isOn: $showProjects).disabled(!panelEnabled)
            Divider()
            SettingsLink { Text("Settings…") }
            Button("Quit PhD Project Manager") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image("MenuBarMark")
                .renderingMode(.template)
                .accessibilityLabel("PhD Project Manager")
            if appState.awaitingCount > 0 { Text("\(appState.awaitingCount)") }
        }

        .environment(\.locale, AppLanguage.current.locale)

        Settings {
            SettingsView()
                .environment(appState)
                .appLanguage()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Configure notification responses before a notification-triggered launch completes.
        guard !Persistence.isRunningTests else { return }
        _ = PlannerStorage.shared
        NotificationService.shared.configure()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !Persistence.isRunningTests else { return }
        AppAppearance.applyCurrent()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in AppAppearance.applyCurrent() }
        }
        Persistence.migrateProjectColors()
        DesktopPanelController.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppState.shared.bringToFront()
        return false
    }
}

enum Keys {
    static let language = "appLanguage"
    static let reportHour = "dailyReportHour"
    static let reportMinute = "dailyReportMinute"
    static let panelEnabled = "desktopPanelEnabled"
    static let panelShowToday = "desktopPanelShowToday"
    static let panelShowWeek = "desktopPanelShowWeek"
    static let panelShowProjects = "desktopPanelShowProjects"
    static let widgetAppearance = "desktopWidgetAppearance"
    static let panelCorner = "desktopPanelCorner"
    static let panelOffsetX = "desktopPanelOffsetX"
    static let panelOffsetY = "desktopPanelOffsetY"
    static let panelScreen = "desktopPanelScreen"
    static let panelLayer = "desktopPanelLayer"
    static let panelOpacity = "desktopPanelOpacity"
    static let smallWidgetSize = "desktopWidgetUnitSide"
    static let appAppearance = "appAppearance"
    static let textSize = "textSize"
    static let firstDayOfWeek = "firstDayOfWeek"
    static let calendarZoom = "calendarZoom"
    static let calendarStartHour = "calendarStartHour"
    static let calendarEndHour = "calendarEndHour"
}

/// App-wide appearance. Dark by default; widgets follow it unless set separately.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }

    var title: String {
        switch self {
        case .system: return L10n.text("System")
        case .light: return L10n.text("Light")
        case .dark: return L10n.text("Dark")
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    @MainActor static func applyCurrent() {
        let value = AppAppearance(rawValue: UserDefaults.standard.string(forKey: Keys.appAppearance) ?? "") ?? .dark
        if NSApp.appearance?.name != value.nsAppearance?.name { NSApp.appearance = value.nsAppearance }
    }
}
