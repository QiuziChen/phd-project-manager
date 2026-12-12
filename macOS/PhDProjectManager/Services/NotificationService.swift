import AppKit
import SwiftData
import UserNotifications

/// Schedules reminders and handles notification actions.
@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()

    enum Category {
        static let blockEnd = "BLOCK_END"
        static let standaloneEnd = "STANDALONE_EVENT_END"
        static let daily = "DAILY_REPORT"
    }

    enum Action {
        static let complete = "COMPLETE"
        static let record = "RECORD_WORK"
        static let skip = "SKIP_EVENT"
        static let review = "REVIEW_EVENT"
        static let openReport = "OPEN_REPORT"
    }

    private let center = UNUserNotificationCenter.current()
    private var resyncTask: Task<Void, Never>?
    private var tickTimer: Timer?
    private var configured = false

    private var context: ModelContext { Persistence.container.mainContext }

    func configure() {
        guard !configured else { return }
        configured = true
        center.delegate = self
        registerCategories()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }

        NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { _ in
            Task { @MainActor in NotificationService.shared.scheduleResync() }
        }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            Task { @MainActor in NotificationService.shared.tick() }
        }
        scheduleResync()
        tick()
    }

    func languageDidChange() {
        guard configured else { return }
        registerCategories()
        scheduleResync()
    }

    private func registerCategories() {
        let record = UNNotificationAction(identifier: Action.record, title: L10n.text("Log Scheduled Time"), options: [])
        let complete = UNNotificationAction(identifier: Action.complete, title: L10n.text("Log Time & Finish Task"), options: [])
        let skip = UNNotificationAction(identifier: Action.skip, title: L10n.text("Skip Event"), options: [])
        let review = UNNotificationAction(identifier: Action.review, title: L10n.text("Adjust Time or Add Note…"), options: [.foreground])
        let blockEnd = UNNotificationCategory(
            identifier: Category.blockEnd,
            actions: [record, complete, skip, review],
            intentIdentifiers: [],
            options: []
        )
        let standaloneEnd = UNNotificationCategory(identifier: Category.standaloneEnd, actions: [record, skip, review],
                                                   intentIdentifiers: [], options: [])
        let open = UNNotificationAction(identifier: Action.openReport, title: L10n.text("Open Daily Report"), options: [.foreground])
        let daily = UNNotificationCategory(identifier: Category.daily, actions: [open], intentIdentifiers: [], options: [])
        center.setNotificationCategories([blockEnd, standaloneEnd, daily])
    }

    // MARK: - Scheduling

    func scheduleResync() {
        guard configured else { return }
        resyncTask?.cancel()
        resyncTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            NotificationService.shared.resync()
        }
    }

    /// Reserve notification slots by scheduling only the next 50 block reminders.
    func resync() {
        let now = Date()
        let planned = BlockStatus.planned.rawValue
        var descriptor = FetchDescriptor<TimeBlock>(
            predicate: #Predicate { $0.statusRaw == planned && $0.end > now && ($0.task != nil || $0.standaloneTitle != nil) },
            sortBy: [SortDescriptor(\.end)]
        )
        descriptor.fetchLimit = 50
        let blocks = (try? context.fetch(descriptor)) ?? []

        center.removeAllPendingNotificationRequests()

        let cal = Calendar.app
        for block in blocks {
            guard let content = Self.reminderContent(for: block) else { continue }
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: block.end)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let request = UNNotificationRequest(identifier: identifier(for: block), content: content, trigger: trigger)
            center.add(request)
        }
        scheduleDailyReport()
    }

    static func reminderContent(for block: TimeBlock) -> UNNotificationContent? {
        guard block.canReview else { return nil }
        let content = UNMutableNotificationContent()
        content.title = L10n.text("Time is up: \(block.displayTitle)")
        let path = block.task?.pathDescription ?? ""
        content.body = (path.isEmpty ? "" : "\(path)\n") + L10n.text("\(Fmt.range(block.start, block.end)) · Log your work or skip this event.")
        content.sound = .default
        content.categoryIdentifier = block.isStandalone ? Category.standaloneEnd : Category.blockEnd
        content.userInfo = ["blockID": block.uid.uuidString, "start": block.start, "end": block.end]
        if let task = block.task {
            content.userInfo["taskID"] = task.uid.uuidString
        } else if let title = block.standaloneTitle {
            content.userInfo["standaloneTitle"] = title
        }
        return content
    }

    private func scheduleDailyReport() {
        let defaults = UserDefaults.standard
        var comps = DateComponents()
        comps.hour = defaults.integer(forKey: Keys.reportHour)
        comps.minute = defaults.integer(forKey: Keys.reportMinute)

        let content = UNMutableNotificationContent()
        content.title = L10n.text("Daily Report")
        content.body = L10n.text("Review today's tasks and confirm your progress.")
        content.sound = .default
        content.categoryIdentifier = Category.daily

        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        center.add(UNNotificationRequest(identifier: "daily-report", content: content, trigger: trigger))
    }

    private func identifier(for block: TimeBlock) -> String {
        "block-\(block.uid.uuidString)"
    }

    func clearDelivered(for block: TimeBlock) {
        center.removeDeliveredNotifications(withIdentifiers: [identifier(for: block)])
    }

    func clearDelivered(for task: TaskItem) {
        center.removeDeliveredNotifications(withIdentifiers: task.blocks.map { identifier(for: $0) })
    }

    // MARK: - Periodic refresh

    func tick() {
        let now = Date()
        AppState.shared.now = now
        let count = awaitingBlocks(now: now).count
        AppState.shared.awaitingCount = count
    }

    func awaitingBlocks(now: Date = Date()) -> [TimeBlock] {
        let planned = BlockStatus.planned.rawValue
        let descriptor = FetchDescriptor<TimeBlock>(
            predicate: #Predicate { $0.statusRaw == planned && $0.end <= now },
            sortBy: [SortDescriptor(\.end)]
        )
        let blocks = (try? context.fetch(descriptor)) ?? []
        return blocks.filter { $0.isAwaiting(at: now) }
    }

    // MARK: - Notification responses

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let action = response.actionIdentifier
        let content = response.notification.request.content
        let category = content.categoryIdentifier
        let blockID = content.userInfo["blockID"] as? String
        let taskID = content.userInfo["taskID"] as? String
        let standaloneTitle = content.userInfo["standaloneTitle"] as? String
        let start = content.userInfo["start"] as? Date
        let end = content.userInfo["end"] as? Date
        Task { @MainActor in
            NotificationService.shared.handle(action: action, category: category, blockID: blockID,
                                              taskID: taskID, standaloneTitle: standaloneTitle, start: start, end: end)
            completionHandler()
        }
    }

    private func handle(action: String, category: String, blockID: String?,
                        taskID: String?, standaloneTitle: String?, start: Date?, end: Date?) {
        let state = AppState.shared
        if category == Category.daily {
            state.showDailyReport = true
            state.bringToFront()
            return
        }
        guard let blockID, let uid = UUID(uuidString: blockID), let block = fetchBlock(uid) else {
            state.bringToFront()
            return
        }
        guard block.canReview else { return }
        // A delivered reminder can outlive a reassignment, a reschedule, or an app update.
        guard block.task?.uid.uuidString == taskID, block.standaloneTitle == standaloneTitle,
              block.start == start, block.end == end else {
            state.openBlock(block)
            return
        }

        switch action {
        case Action.record, Action.complete:
            guard block.isAwaiting(),
                  Scheduler.recordWork(block, actualStart: block.start, actualEnd: block.end,
                                       completeTask: action == Action.complete, in: context) else { return }
        case Action.skip:
            guard block.isAwaiting() else { return }
            Scheduler.skip(block)
        default:
            // Opens the editable review for a notification click or an older extension action.
            state.openBlock(block)
            return
        }
        Scheduler.commit(context)
    }

    private func fetchBlock(_ uid: UUID) -> TimeBlock? {
        let descriptor = FetchDescriptor<TimeBlock>(predicate: #Predicate { $0.uid == uid })
        return try? context.fetch(descriptor).first
    }
}
