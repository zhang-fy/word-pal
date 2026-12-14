import Foundation

/// 喝水 / 站立定时提醒：到期后走伙伴气泡，不发系统通知。
@MainActor
final class WellnessScheduler {
    static let shared = WellnessScheduler()

    private enum Kind { case water, stand }

    private var waterTask: Task<Void, Never>?
    private var standTask: Task<Void, Never>?
    private var lastToastAt: Date?

    private static let toastCooldown: TimeInterval = 8

    private static let waterLines = [
        "该喝口水啦～",
        "润润嗓子，单词记得更牢",
        "牛马，站起来饮水了！！！",
        "水才是今日份续命 buff",
        "别卷了，先干一杯水再说",
    ]

    private static let standLines = [
        "起来站一站，伸个懒腰",
        "屁股离开椅子三分钟，不扣工钱！！！",
        "中年人，该起来动动你的老腰了",
        "久坐刺客来了，先站起来反击",
        "腿不是摆设，走走再说复习",
    ]

    func start() {
        reschedule()
    }

    /// 其它路径弹出的伙伴气泡也计入冷却（如空队列提示）。
    func noteExternalToast() {
        lastToastAt = Date()
    }

    /// 设置变更后重排倒计时（从现在起再等完整间隔）。
    func reschedule() {
        waterTask?.cancel()
        standTask?.cancel()
        waterTask = nil
        standTask = nil

        let s = AppState.shared.settings
        if s.waterReminderEnabled {
            waterTask = makeLoop(kind: .water, minutes: s.waterReminderMinutes)
        }
        if s.standReminderEnabled {
            standTask = makeLoop(kind: .stand, minutes: s.standReminderMinutes)
        }
    }

    private func makeLoop(kind: Kind, minutes: Int) -> Task<Void, Never> {
        let seconds = max(60, minutes * 60)
        return Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                await MainActor.run { self?.fire(kind) }
            }
        }
    }

    private func fire(_ kind: Kind) {
        guard canShowToast() else { return }
        let line: String
        switch kind {
        case .water: line = Self.waterLines.randomElement()!
        case .stand: line = Self.standLines.randomElement()!
        }
        lastToastAt = Date()
        let cue: CompanionPanelController.WellnessCue = (kind == .water) ? .water : .stand
        CompanionPanelController.shared.playWellnessCue(cue)
        // 健康提醒文案稍长，多留一会儿方便看清
        CompanionPanelController.shared.showToast(line, visibleSeconds: 6)
    }

    private func canShowToast() -> Bool {
        let state = AppState.shared
        if state.reminderPaused { return false }
        if state.settings.reminderMode == .menuBarOnly { return false }
        if ReviewPanelController.shared.isVisible { return false }
        if CompanionPanelController.shared.isShowingToast { return false }
        if let last = lastToastAt, Date().timeIntervalSince(last) < Self.toastCooldown {
            return false
        }
        return true
    }
}
