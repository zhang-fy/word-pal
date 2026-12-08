import AppKit
import UserNotifications
import WordKit

/// 到期调度总装：60s tick 刷新到期数 → 广播 wordpalDueChanged → 伙伴可见性 → 三档模式行动。
/// wordpalSnooze 顺延 30min；wordpalRequestReview 立即开始复习；menuBarOnly 走系统通知且 30min 限频。
@MainActor
final class ReminderScheduler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderScheduler()
    private var timer: Timer?
    private var snoozedUntil: Date?
    private var lastNotifiedAt: Date?

    func start() {
        let center = UNUserNotificationCenter.current()
        // App 前台也展示横幅（menuBarOnly 档可用性）；真机横幅确认留 T14 用户验收
        center.delegate = self
        center.requestAuthorization(options: [.alert]) { granted, error in
            if let error {
                NSLog("WordPal: 通知权限请求失败: %@", error.localizedDescription)
            } else {
                NSLog("WordPal: 通知权限 granted=%@", granted ? "true" : "false")
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        NotificationCenter.default.addObserver(forName: .wordpalSnooze, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.snoozedUntil = Date().addingTimeInterval(1800) }
        }
        NotificationCenter.default.addObserver(forName: .wordpalRequestReview, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.startReview(userInitiated: true) }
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
            // 面板可见则跳过自动弹：避免 tick 重入 show() 重置进度/计时器相位竞态
            if !SystemState.isSuppressed, !ReviewPanelController.shared.isVisible {
                startReview(userInitiated: false)
            }
        }
    }

    func startReview(userInitiated: Bool) {
        let items = (try? AppState.shared.store.dueWords(now: Date(), limit: AppState.shared.settings.batchSize)) ?? []
        ReviewPanelController.shared.show(items: items, userInitiated: userInitiated)
    }

    /// App 处于前台时系统通知也以横幅+声音展示（否则 menuBarOnly 档在前台收不到任何提醒）
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    private func postNotification(count: Int) {
        let content = UNMutableNotificationContent()
        content.title = "单词本"
        content.body = "\(count) 个单词到期，点菜单栏开始复习"
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
