import SwiftUI
import AppKit
import UserNotifications
import ServiceManagement

struct SettingsView: View {
    @AppStorage(Keys.reportHour) private var hour = 18
    @AppStorage(Keys.reportMinute) private var minute = 0
    @State private var authorization: UNAuthorizationStatus = .notDetermined

    @AppStorage(Keys.panelEnabled) private var panelEnabled = true
    @AppStorage(Keys.panelShowToday) private var panelShowToday = true
    @AppStorage(Keys.panelShowWeek) private var panelShowWeek = true
    @AppStorage(Keys.panelShowProjects) private var panelShowProjects = true
    @AppStorage(Keys.panelCorner) private var panelCorner = PanelCorner.topRight.rawValue
    @AppStorage(Keys.panelLayer) private var panelLayer = PanelLayer.wallpaper.rawValue
    @AppStorage(Keys.panelOpacity) private var panelOpacity = 0.85
    @AppStorage(Keys.panelWidth) private var panelWidth = 340.0

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchError: String?

    private var reportTime: Binding<Date> {
        Binding(
            get: {
                Calendar.app.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
            },
            set: { newValue in
                let comps = Calendar.app.dateComponents([.hour, .minute], from: newValue)
                hour = comps.hour ?? 18
                minute = comps.minute ?? 0
                NotificationService.shared.scheduleResync()
            }
        )
    }

    var body: some View {
        Form {
            Section("提醒") {
                DatePicker("每日汇报时间", selection: reportTime, displayedComponents: .hourAndMinute)
                LabeledContent("通知权限") {
                    switch authorization {
                    case .authorized, .provisional:
                        Text("已开启").foregroundStyle(.green)
                    case .denied:
                        Button("已关闭，去系统设置开启") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    default:
                        Text("未设置").foregroundStyle(.secondary)
                    }
                }
                Text("每个时间块结束时会提醒你确认完成情况；通知上可以直接选择「完成」或「延长」。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("桌面面板") {
                Toggle("在桌面上显示面板（⇧⌘D）", isOn: $panelEnabled)
                Group {
                    LabeledContent("显示内容") {
                        HStack(spacing: 12) {
                            Toggle("今日", isOn: $panelShowToday)
                            Toggle("本周", isOn: $panelShowWeek)
                            Toggle("项目", isOn: $panelShowProjects)
                        }
                        .toggleStyle(.checkbox)
                    }
                    Picker("位置", selection: $panelCorner) {
                        ForEach(PanelCorner.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    Picker("层级", selection: $panelLayer) {
                        ForEach(PanelLayer.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    LabeledContent("宽度") {
                        Slider(value: $panelWidth, in: 280...480, step: 20)
                    }
                    LabeledContent("背景不透明度") {
                        Slider(value: $panelOpacity, in: 0.3...1)
                    }
                    Text("壁纸层：面板在桌面图标下方，点击会穿透到桌面。选「桌面图标之上」可以点击时间块直接确认完成或延长。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .disabled(!panelEnabled)
            }

            Section("通用") {
                Toggle("登录时自动启动", isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))
                if let launchError {
                    Text(launchError).font(.caption).foregroundStyle(.red)
                }
                Text("桌面面板和提醒都需要 App 在后台运行；关闭主窗口不会退出。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .padding(.vertical, 8)
        .task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            authorization = settings.authorizationStatus
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchError = nil
        } catch {
            launchError = "设置失败：\(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
