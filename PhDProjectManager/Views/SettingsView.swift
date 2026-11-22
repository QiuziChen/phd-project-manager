import SwiftUI
import AppKit
import UserNotifications

struct SettingsView: View {
    @AppStorage(Keys.reportHour) private var hour = 18
    @AppStorage(Keys.reportMinute) private var minute = 0
    @State private var authorization: UNAuthorizationStatus = .notDetermined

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
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .padding(.vertical, 8)
        .task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            authorization = settings.authorizationStatus
        }
    }
}
