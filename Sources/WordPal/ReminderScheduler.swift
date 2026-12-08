import AppKit
import UserNotifications
import WordKit

/// 到期调度总装：60s tick 刷新到期数 → 广播 wordpalDueChanged → 伙伴可见性 → 三档模式行动。
/// wordpalSnooze 顺延 30min；wordpalRequestReview 立即开始复习；menuBarOnly 走系统通知且 30min 限频。
@MainActor
final class ReminderScheduler {
    static let shared = ReminderScheduler()
    private var timer: Timer?
    private var snoozedUntil: Date?
    private var lastNotifiedAt: Date?

    func start() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        NotificationCenter.default.addObserver(forName: .wordpalSnooze, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.snoozedUntil = Date().addingTimeInterval(1800) }
        }
        NotificationCenter.default.addObserver(forName: .wordpalRequestReview, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.startReview() }
        }
        tick()
    }

    func tick() {
        let state = AppState.shared
        state.refresh()
        NotificationCenter.default.post(name: .wordpalDueChanged, object: nil, userInfo: ["count": state.dueCount])
        CompanionPanelController.shared.updateVisibility()
        guard !state.reminderPaused, state.dueCount > 0 else { return }
        if let until = snoozedUntil {
            if Date() < until { return }
            snoozedUntil = nil
        }
        switch state.settings.reminderMode {
        case .menuBarOnly:
            if lastNotifiedAt == nil || Date().timeIntervalSince(lastNotifiedAt!) > 1800 {
                lastNotifiedAt = Date()
                postNotification(count: state.dueCount)
            }
        case .companionOnly:
            break // 角标已通过 wordpalDueChanged 更新
        case .companionAndAuto:
            if !SystemState.isSuppressed { startReview() }
        }
    }

    func startReview() {
        let items = (try? AppState.shared.store.dueWords(now: Date(), limit: AppState.shared.settings.batchSize)) ?? []
        ReviewPanelController.shared.show(items: items)
    }

    private func postNotification(count: Int) {
        let content = UNMutableNotificationContent()
        content.title = "单词本"
        content.body = "\(count) 个单词到期，点菜单栏开始复习"
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
