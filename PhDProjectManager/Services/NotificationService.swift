import AppKit
import SwiftData
import UserNotifications

/// Schedules reminders and handles notification actions.
@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()

    enum Category {
        static let blockEnd = "BLOCK_END"
        static let daily = "DAILY_REPORT"
    }

    enum Action {
        static let complete = "COMPLETE"
        static let extend30 = "EXTEND_30"
        static let extend60 = "EXTEND_60"
        static let extendTomorrow = "EXTEND_TOMORROW"
        static let extendCustom = "EXTEND_CUSTOM"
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

    private func registerCategories() {
        let complete = UNNotificationAction(identifier: Action.complete, title: "Mark Complete", options: [])
        let ext30 = UNNotificationAction(identifier: Action.extend30, title: "Extend by 30 Minutes", options: [])
        let ext60 = UNNotificationAction(identifier: Action.extend60, title: "Extend by 1 Hour", options: [])
        let tomorrow = UNNotificationAction(identifier: Action.extendTomorrow, title: "Continue Tomorrow at the Same Time", options: [])
        let custom = UNNotificationAction(identifier: Action.extendCustom, title: "Custom Extension…", options: [.foreground])
        let blockEnd = UNNotificationCategory(
            identifier: Category.blockEnd,
            actions: [complete, ext30, ext60, tomorrow, custom],
            intentIdentifiers: [],
            options: []
        )
        let open = UNNotificationAction(identifier: Action.openReport, title: "Open Daily Report", options: [.foreground])
        let daily = UNNotificationCategory(identifier: Category.daily, actions: [open], intentIdentifiers: [], options: [])
        center.setNotificationCategories([blockEnd, daily])
    }

    // MARK: - Scheduling

    func scheduleResync() {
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
            predicate: #Predicate { $0.statusRaw == planned && $0.end > now },
            sortBy: [SortDescriptor(\.end)]
        )
        descriptor.fetchLimit = 50
        let blocks = (try? context.fetch(descriptor)) ?? []

        center.removeAllPendingNotificationRequests()

        let cal = Calendar.app
        for block in blocks {
            guard let task = block.task, !task.isCompleted else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Time is up: \(block.displayTitle)"
            let path = task.pathDescription
            content.body = (path.isEmpty ? "" : "\(path)\n") + "\(Fmt.range(block.start, block.end)) · Did you finish?"
            content.sound = .default
            content.categoryIdentifier = Category.blockEnd
            content.userInfo = ["blockID": block.uid.uuidString]

            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: block.end)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let request = UNNotificationRequest(identifier: identifier(for: block), content: content, trigger: trigger)
            center.add(request)
        }
        scheduleDailyReport()
    }

    private func scheduleDailyReport() {
        let defaults = UserDefaults.standard
        var comps = DateComponents()
        comps.hour = defaults.integer(forKey: Keys.reportHour)
        comps.minute = defaults.integer(forKey: Keys.reportMinute)

        let content = UNMutableNotificationContent()
        content.title = "Daily Report"
        content.body = "Review today's tasks and confirm your progress."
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
        Task { @MainActor in
            NotificationService.shared.handle(action: action, category: category, blockID: blockID)
            completionHandler()
        }
    }

    private func handle(action: String, category: String, blockID: String?) {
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
        // Open the app if the block was already reviewed.
        guard block.status == .planned, let task = block.task, !task.isCompleted else {
            state.bringToFront()
            return
        }

        switch action {
        case Action.complete:
            Scheduler.complete(task, respondingTo: block, in: context)
        case Action.extend30:
            Scheduler.extend(block, preset: .minutes(30), in: context)
        case Action.extend60:
            Scheduler.extend(block, preset: .minutes(60), in: context)
        case Action.extendTomorrow:
            Scheduler.extend(block, preset: .tomorrowSameTime, in: context)
        default:
            // Open the review sheet for a notification click or custom extension.
            state.selection = .today
            state.confirmingBlock = block
            state.bringToFront()
            return
        }
        Scheduler.commit(context)
    }

    private func fetchBlock(_ uid: UUID) -> TimeBlock? {
        let descriptor = FetchDescriptor<TimeBlock>(predicate: #Predicate { $0.uid == uid })
        return try? context.fetch(descriptor).first
    }
}
