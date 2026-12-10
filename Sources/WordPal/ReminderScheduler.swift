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
        // 冷藏抽查：毕业 90 天未复习的词回来抽查一次
        _ = try? AppState.shared.store.spotCheckGraduated(now: Date(), olderThanDays: 90)
        // 断网兜底存的词，联网后自动补全释义（每 tick 最多 3 个）
        if AppState.shared.settings.llmConfig.isConfigured {
            let pending = (try? AppState.shared.store.pendingDefinitions()) ?? []
            for word in pending.prefix(3) {
                Task {
                    if let c = try? await AppState.shared.llm.define(term: word.term) {
                        try? AppState.shared.store.updateDefinition(
                            wordId: word.id, phonetic: c.phonetic, pos: c.pos,
                            contextMeaning: c.contextMeaning, generalMeaning: c.generalMeaning,
                            relatedForms: RelatedForms.sanitize(c.relatedForms, primaryTerm: word.term)
                        )
                        AppState.shared.refresh()
                    }
                }
            }
        }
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
            // 主屏全屏才抑制自动弹；副屏全屏不挡主屏桌面复习
            if !SystemState.isSuppressed(on: NSScreen.main), !ReviewPanelController.shared.isVisible {
                startReview(userInitiated: false)
            }
        }
    }

    func startReview(userInitiated: Bool) {
        let items = (try? AppState.shared.store.dueWords(now: Date(), limit: AppState.shared.settings.batchSize)) ?? []
        if items.isEmpty {
            // 自动弹路径保持安静；用户主动点伙伴/菜单时给反馈，避免像点了没反应
            guard userInitiated else { return }
            if AppState.shared.settings.reminderMode != .menuBarOnly {
                CompanionPanelController.shared.showEmptyQueueToast()
            } else {
                let alert = NSAlert()
                alert.messageText = "暂无到期单词"
                alert.informativeText = "现在没有需要复习的词，去存几个新词或稍后再来吧。"
                alert.alertStyle = .informational
                alert.runModal()
            }
            return
        }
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
