import SwiftUI
import AppKit
import UserNotifications
import ServiceManagement

struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Bindable private var preferences = LanguagePreferences.shared
    @AppStorage(Keys.reportHour) private var hour = 18
    @AppStorage(Keys.reportMinute) private var minute = 0
    @State private var authorization: UNAuthorizationStatus = .notDetermined

    @AppStorage(Keys.appAppearance) private var appAppearance = AppAppearance.dark.rawValue
    @AppStorage(Keys.textSize) private var textSize = TextSize.large.rawValue
    @AppStorage(Keys.calendarStartHour) private var calendarStart = 10
    @AppStorage(Keys.calendarEndHour) private var calendarEnd = 20
    @AppStorage(Keys.panelEnabled) private var panelEnabled = true
    @AppStorage(Keys.panelShowToday) private var panelShowToday = true
    @AppStorage(Keys.panelShowWeek) private var panelShowWeek = true
    @AppStorage(Keys.panelShowProjects) private var panelShowProjects = true
    @AppStorage(Keys.widgetAppearance) private var widgetAppearance = WidgetAppearance.system.rawValue
    @AppStorage(Keys.panelLayer) private var panelLayer = PanelLayer.aboveIcons.rawValue
    @AppStorage(Keys.panelOpacity) private var panelOpacity = 0.85
    @AppStorage(Keys.smallWidgetSize) private var unit = Double(DesktopWidget.defaultUnit)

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
        @Bindable var appState = appState
        TabView {
            Tab("General", systemImage: "gearshape") {
                Form {
                    Section("Language") {
                        Picker("Language", selection: $preferences.language) {
                            ForEach(AppLanguage.allCases, id: \.self) { Text(verbatim: $0.name).tag($0) }
                        }
                        .onChange(of: preferences.language) {
                            NotificationService.shared.languageDidChange()
                        }
                    }

                    Section("Appearance") {
                        Picker("Appearance", selection: $appAppearance) {
                            ForEach(AppAppearance.allCases) { Text($0.title).tag($0.rawValue) }
                        }
                        .pickerStyle(.segmented)
                        Picker("Text size", selection: $textSize) {
                            ForEach(TextSize.allCases) { Text($0.title).tag($0.rawValue) }
                        }
                        .pickerStyle(.segmented)
                    }

                    Section("Calendar") {
                        Picker("First day of the week", selection: $appState.calendar.firstWeekday) {
                            let names = appState.calendar.displayCalendar.weekdaySymbols
                            ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { day in
                                Text(verbatim: names[day - 1]).tag(day)
                            }
                        }
                        Text("Applies to calendars and date pickers. Weekly reviews still start on Monday.")
                            .font(.appCallout)
                            .foregroundStyle(.secondary)
                        Picker("Opens at", selection: $calendarStart) {
                            ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                        }
                        .onChange(of: calendarStart) { calendarEnd = max(calendarEnd, calendarStart + 1) }
                        Picker("Shows until", selection: $calendarEnd) {
                            ForEach((calendarStart + 1)...24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                        }
                        Text("The calendar opens scrolled to this range; scroll or zoom (⌘− / ⌘=) to see more.")
                            .font(.appCallout)
                            .foregroundStyle(.secondary)
                    }

                    Section("Startup") {
                        Toggle("Launch at login", isOn: Binding(
                            get: { launchAtLogin },
                            set: { setLaunchAtLogin($0) }
                        ))
                        if let launchError {
                            Text(launchError).font(.appCallout).foregroundStyle(.red)
                        }
                        Text("Widgets and reminders stay active when you close the main window.")
                            .font(.appCallout)
                            .foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
            }
            Tab("Reminders", systemImage: "bell.badge") {
                Form {
                    Section("Reminders") {
                        DatePicker("Daily report time", selection: reportTime, displayedComponents: .hourAndMinute)
                        LabeledContent("Notification permission") {
                            switch authorization {
                            case .authorized, .provisional:
                                Text("Enabled").foregroundStyle(.green)
                            case .denied:
                                Button("Open System Settings to Enable") {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                            default:
                                Text("Not requested").foregroundStyle(.secondary)
                            }
                        }
                        Text("When an event ends, the notification lets you record the time, finish the task, or skip the event.")
                            .font(.appCallout)
                            .foregroundStyle(.secondary)
                    }

                }
                .formStyle(.grouped)
            }
            Tab("Storage", systemImage: "externaldrive") {
                StorageSettingsView()
            }
            Tab("Desktop Widgets", systemImage: "rectangle.3.group") {
                Form {
                    Section("Desktop Widgets") {
                        Toggle("Show desktop widgets (⇧⌘D)", isOn: $panelEnabled)
                        Group {
                            LabeledContent("Visible widgets") {
                                HStack(spacing: 12) {
                                    Toggle("Today", isOn: $panelShowToday)
                                    Toggle("Week", isOn: $panelShowWeek)
                                    Toggle("Projects", isOn: $panelShowProjects)
                                }
                                .toggleStyle(.checkbox)
                            }
                            LabeledContent("Position") {
                                HStack(spacing: 8) {
                                    Text(panelLayer == PanelLayer.aboveIcons.rawValue ? L10n.text("Drag a widget to move it") : L10n.text("Select Desktop to enable dragging"))
                                        .foregroundStyle(.secondary)
                                    Menu("Reset Layout") {
                                        ForEach(PanelCorner.allCases) { corner in
                                            Button(corner.title) { DesktopPanelController.align(at: corner) }
                                        }
                                    }
                                    .fixedSize()
                                }
                            }
                            Picker("Layer", selection: $panelLayer) {
                                ForEach(PanelLayer.allCases) { Text($0.title).tag($0.rawValue) }
                            }
                            LabeledContent("Small widget unit") {
                                Stepper("\(Int(unit)) pt", value: $unit, in: 120...200, step: 1)
                            }
                            Picker("Appearance", selection: $widgetAppearance) {
                                ForEach(WidgetAppearance.allCases) { Text($0.title).tag($0.rawValue) }
                            }
                            LabeledContent("Background opacity") {
                                HStack {
                                    Slider(value: $panelOpacity, in: 0...1)
                                    Text("\(Int((panelOpacity * 100).rounded()))%")
                                        .monospacedDigit()
                                        .frame(width: 40, alignment: .trailing)
                                }
                            }
                            Text("Widgets sit below ordinary windows, like system widgets. Drag one anywhere: it snaps to the widget grid and next to other widgets. Click a widget to open the app. Raise the opacity for easier reading over busy wallpapers. Wallpaper mode passes clicks through to the desktop.")
                                .font(.appCallout)
                                .foregroundStyle(.secondary)
                        }
                        .disabled(!panelEnabled)
                    }

                }
                .formStyle(.grouped)
            }
        }
        .font(.appBody)
        .id(textSize)
        .frame(width: 680)
        .frame(minHeight: 540)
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
            launchError = L10n.text("Could not update settings: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
