import AppKit
import SwiftUI
import WordKit

/// 伙伴面板几何：略小于早期 96pt，更接近常见桌宠观感。
enum CompanionLayout {
    static let panelWidth: CGFloat = 112
    static let panelHeight: CGFloat = 148
    static let spriteWidth: CGFloat = 72
    static let spriteHeight: CGFloat = 78
}

@MainActor
final class CompanionModel: ObservableObject {
    @Published var dueCount = 0
    @Published var happy = false
    /// 「不认识」短时共情
    @Published var sad = false
    /// 复习面板打开中
    @Published var reviewing = false
    /// 待机短时活力动作（running / waiting / waving）；nil 表示未在 ambient
    @Published var ambient: PetState?
    /// 健康提醒短时动作（喝水 waving / 站立 running）
    @Published var wellness: PetState?
    @Published var hovering = false
    /// 拖动水平方向：nil 表示未在拖
    @Published var dragDirection: DragDirection?
    /// 伙伴旁短暂提示（如「暂无到期词」）
    @Published var toast: String?
    /// 气泡弹出动画开关（无 @State，用 ViewModel 驱动 spring）
    @Published var toastPopped = false
    @Published var frames: [CGImage] = []
    @Published var fps: Double = 6
    @Published var hasPet = false

    enum DragDirection {
        case left, right
    }
}

@MainActor
final class CompanionPanelController: NSObject, NSWindowDelegate {
    static let shared = CompanionPanelController()
    let model = CompanionModel()
    private var panel: NSPanel?
    /// 只缓存「当前宠物」的少量状态帧（已是缩小图）；换宠物时整表清空。
    private var frameCache: [PetState: [CGImage]] = [:]
    private var cachedPackId: String?
    private var happyTask: Task<Void, Never>?
    private var sadTask: Task<Void, Never>?
    private var ambientLoopTask: Task<Void, Never>?
    private var ambientPlayTask: Task<Void, Never>?
    private var wellnessTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var lastAnimKey: String?

    private static let ambientPool: [PetState] = [.running, .waiting, .waving]
    private static let ambientDuration: Duration = .seconds(2)
    private static let failedDuration: Duration = .milliseconds(1500)
    private static let wellnessDuration: Duration = .seconds(6)

    enum WellnessCue {
        case water, stand
    }

    func start() {
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: CompanionLayout.panelWidth, height: CompanionLayout.panelHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        // 置顶 + 全屏辅助：与 Codex 桌宠类似
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        // 自定义拖动以切换跑步动画（不用系统 isMovableByWindowBackground）
        p.isMovableByWindowBackground = false
        p.hidesOnDeactivate = false
        p.delegate = self

        let chrome = CompanionChromeView(frame: NSRect(x: 0, y: 0, width: CompanionLayout.panelWidth, height: CompanionLayout.panelHeight))
        chrome.controller = self
        let hosting = NSHostingView(rootView: CompanionView(model: model))
        hosting.frame = chrome.bounds
        hosting.autoresizingMask = [.width, .height]
        chrome.addSubview(hosting)
        p.contentView = chrome

        let s = AppState.shared.settings
        p.setFrameOrigin(clampedOrigin(NSPoint(x: s.companionX, y: s.companionY), size: p.frame.size))
        panel = p
        model.dueCount = AppState.shared.dueCount
        refreshFrames()
        updateVisibility()
        startAmbientLoop()

        NotificationCenter.default.addObserver(forName: .wordpalDueChanged, object: nil, queue: .main) { [weak self] note in
            let count = (note.userInfo?["count"] as? Int) ?? 0
            Task { @MainActor in
                self?.model.dueCount = count
                self?.refreshFrames()
                self?.updateVisibility()
            }
        }
        NotificationCenter.default.addObserver(forName: .wordpalReviewFinished, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.playHappy() }
        }
        NotificationCenter.default.addObserver(forName: .wordpalReviewFailed, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.playFailed() }
        }
        NotificationCenter.default.addObserver(forName: .wordpalReviewSession, object: nil, queue: .main) { [weak self] note in
            let active = (note.userInfo?["active"] as? Bool) ?? false
            Task { @MainActor in self?.setReviewing(active) }
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard let p = panel else { return }
        AppState.shared.settings.companionX = p.frame.origin.x
        AppState.shared.settings.companionY = p.frame.origin.y
    }

    private var selectedPack: PetPack? {
        let pets = AppState.shared.pets
        let id = AppState.shared.settings.selectedPetId
        return pets.first { $0.id == id } ?? pets.first
    }

    /// 优先级：开心 > 共情 > 拖动跑 > 复习中 > 健康提醒 > ambient > 悬停 > 到期招手 / 待机
    private var currentState: PetState {
        if model.happy { return .jumping }
        if model.sad { return .failed }
        if let dir = model.dragDirection {
            return dir == .left ? .runningLeft : .runningRight
        }
        if model.reviewing { return .review }
        if let wellness = model.wellness { return wellness }
        if let ambient = model.ambient { return ambient }
        if model.hovering {
            return model.dueCount > 0 ? .waving : .waiting
        }
        return model.dueCount > 0 ? .waving : .idle
    }

    func refreshFrames() {
        guard let pack = selectedPack else {
            model.hasPet = false
            model.frames = []
            lastAnimKey = nil
            frameCache.removeAll(keepingCapacity: false)
            cachedPackId = nil
            return
        }
        if cachedPackId != pack.id {
            frameCache.removeAll(keepingCapacity: false)
            cachedPackId = pack.id
            lastAnimKey = nil
        }
        model.hasPet = true
        let state = currentState
        let key = pack.id + ":" + String(state.rawValue)
        if key == lastAnimKey, !model.frames.isEmpty { return }
        lastAnimKey = key
        if let cached = frameCache[state] {
            model.frames = cached
        } else {
            let frames = (try? AppState.shared.petLibrary.frames(pack: pack, state: state)) ?? []
            // 限制缓存状态数，避免拖动/ambient 把所有行都堆在内存里
            if frameCache.count >= 4 {
                let keep: Set<PetState> = [state, .idle]
                frameCache = frameCache.filter { keep.contains($0.key) }
            }
            frameCache[state] = frames
            model.frames = frames
        }
        model.fps = (state == .idle || state == .waiting || state == .review) ? 6 : 8
    }

    func setHovering(_ on: Bool) {
        guard model.hovering != on else { return }
        model.hovering = on
        if on {
            clearAmbient()
            clearWellness()
        }
        if model.dragDirection == nil, !model.happy, !model.sad {
            refreshFrames()
        }
    }

    func dragMoved(deltaX: CGFloat, deltaY: CGFloat) {
        guard let p = panel else { return }
        clearAmbient()
        clearWellness()
        // NSEvent.deltaY：正值=鼠标上移；实测跟随窗口时需取反才与光标同向
        let next = clampedOrigin(
            NSPoint(x: p.frame.origin.x + deltaX, y: p.frame.origin.y - deltaY),
            size: p.frame.size
        )
        p.setFrameOrigin(next)
        AppState.shared.settings.companionX = next.x
        AppState.shared.settings.companionY = next.y

        let dir: CompanionModel.DragDirection = deltaX < 0 ? .left : .right
        if model.dragDirection != dir {
            model.dragDirection = dir
            refreshFrames()
        }
    }

    func endDrag() {
        guard model.dragDirection != nil else { return }
        model.dragDirection = nil
        refreshFrames()
    }

    private func setReviewing(_ active: Bool) {
        guard model.reviewing != active else { return }
        model.reviewing = active
        if active {
            clearAmbient()
            clearWellness()
        }
        refreshFrames()
    }

    private func playHappy() {
        clearAmbient()
        clearWellness()
        model.sad = false
        sadTask?.cancel()
        model.happy = true
        refreshFrames()
        happyTask?.cancel()
        happyTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.model.happy = false
            self?.model.dueCount = AppState.shared.dueCount
            self?.refreshFrames()
            self?.updateVisibility()
        }
    }

    private func playFailed() {
        // 开心动画优先：本轮刚结束时的 jumping 不被 failed 打断
        guard !model.happy else { return }
        clearAmbient()
        clearWellness()
        model.sad = true
        refreshFrames()
        sadTask?.cancel()
        sadTask = Task { [weak self] in
            try? await Task.sleep(for: Self.failedDuration)
            guard !Task.isCancelled else { return }
            self?.model.sad = false
            self?.refreshFrames()
        }
    }

    /// 健康提醒配套动作：喝水招手，站立原地跑（缺行回退 idle）。
    func playWellnessCue(_ cue: WellnessCue) {
        guard !model.happy, !model.sad, model.dragDirection == nil, !model.reviewing else { return }
        clearAmbient()
        let pose: PetState = (cue == .water) ? .waving : .running
        model.wellness = pose
        refreshFrames()
        wellnessTask?.cancel()
        wellnessTask = Task { [weak self] in
            try? await Task.sleep(for: Self.wellnessDuration)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                self.model.wellness = nil
                self.refreshFrames()
            }
        }
    }

    private var canPlayAmbient: Bool {
        !model.happy
            && !model.sad
            && model.dragDirection == nil
            && !model.reviewing
            && model.wellness == nil
            && !model.hovering
            && model.dueCount == 0
            && model.hasPet
    }

    private func startAmbientLoop() {
        ambientLoopTask?.cancel()
        ambientLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                let wait = Double.random(in: 25...45)
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                await MainActor.run { self?.playAmbientIfAllowed() }
            }
        }
    }

    private func playAmbientIfAllowed() {
        guard canPlayAmbient else { return }
        let pick = Self.ambientPool.randomElement() ?? .waiting
        model.ambient = pick
        refreshFrames()
        ambientPlayTask?.cancel()
        ambientPlayTask = Task { [weak self] in
            try? await Task.sleep(for: Self.ambientDuration)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                self.model.ambient = nil
                self.refreshFrames()
            }
        }
    }

    private func clearAmbient() {
        ambientPlayTask?.cancel()
        guard model.ambient != nil else { return }
        model.ambient = nil
        // 调用方若接着 refreshFrames 也无妨；此处保证仅清 ambient 时画面立刻回到 idle/waving
        refreshFrames()
    }

    private func clearWellness() {
        wellnessTask?.cancel()
        guard model.wellness != nil else { return }
        model.wellness = nil
        refreshFrames()
    }

    func updateVisibility() {
        let hidden = AppState.shared.settings.reminderMode == .menuBarOnly
        if hidden {
            panel?.orderOut(nil)
        } else {
            ensureOnScreen()
            panel?.orderFrontRegardless()
        }
    }

    func ensureOnScreen() {
        guard let p = panel else { return }
        let origin = clampedOrigin(p.frame.origin, size: p.frame.size)
        if origin != p.frame.origin {
            p.setFrameOrigin(origin)
            AppState.shared.settings.companionX = origin.x
            AppState.shared.settings.companionY = origin.y
        }
    }

    private func clampedOrigin(_ origin: NSPoint, size: NSSize) -> NSPoint {
        let rect = NSRect(origin: origin, size: size)
        if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect) }) {
            return origin
        }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return origin }
        let vf = screen.visibleFrame
        return NSPoint(x: vf.maxX - size.width - 40, y: vf.minY + 40)
    }

    func requestReviewFromClick() {
        NotificationCenter.default.post(name: .wordpalRequestReview, object: nil)
    }

    private static let emptyQueueLines = [
        "一个到期词都没有，摸鱼合法！",
        "词库今天很乖，先去玩会儿～",
        "空空如也～晚点再来找我复习吧",
        "你存的词还在冬眠，先歇口气",
        "零待办达成！我先打个滚～",
        "没有到期词，但有我陪你发呆",
    ]

    /// 气泡是否仍在展示（健康提醒冷却用）。
    var isShowingToast: Bool { model.toast != nil }

    func showEmptyQueueToast() {
        showToast(Self.emptyQueueLines.randomElement()!)
    }

    /// - Parameter visibleSeconds: 气泡保持可见的秒数（不含弹出/收起动画）。
    func showToast(_ text: String, visibleSeconds: Double = 2.4) {
        toastTask?.cancel()
        model.toastPopped = false
        model.toast = text
        WellnessScheduler.shared.noteExternalToast()
        let hold = max(1.0, visibleSeconds)
        toastTask = Task { [weak self] in
            // 下一拍再弹开，触发 spring
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.model.toastPopped = true }
            try? await Task.sleep(for: .seconds(hold))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                withAnimation(.easeIn(duration: 0.18)) {
                    self.model.toastPopped = false
                }
            }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                if self.model.toast == text {
                    self.model.toast = nil
                }
            }
        }
    }
}

/// 承接悬停 / 拖动 / 单击，驱动跑步与互动动画。
final class CompanionChromeView: NSView {
    weak var controller: CompanionPanelController?
    private var tracking: NSTrackingArea?
    private var mouseDownPoint: NSPoint?
    private var didDrag = false

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 吞掉子视图（HostingView）命中，保证拖动/悬停都走本视图。
    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect, .assumeInside],
            owner: self,
            userInfo: nil
        )
        tracking = area
        addTrackingArea(area)
    }

    override func mouseEntered(with event: NSEvent) {
        Task { @MainActor in controller?.setHovering(true) }
    }

    override func mouseExited(with event: NSEvent) {
        Task { @MainActor in controller?.setHovering(false) }
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = event.locationInWindow
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        didDrag = true
        // deltaY：正值表示鼠标上移，与 AppKit 窗口原点一致
        Task { @MainActor in
            controller?.dragMoved(deltaX: event.deltaX, deltaY: event.deltaY)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let wasDrag = didDrag
        mouseDownPoint = nil
        didDrag = false
        Task { @MainActor in
            if wasDrag {
                controller?.endDrag()
            } else {
                controller?.requestReviewFromClick()
            }
        }
    }
}

struct CompanionView: View {
    @ObservedObject var model: CompanionModel

    var body: some View {
        VStack(spacing: 2) {
            if let toast = model.toast {
                CompanionSpeechBubble(text: toast)
                    .scaleEffect(model.toastPopped ? 1 : 0.55, anchor: .bottom)
                    .opacity(model.toastPopped ? 1 : 0)
                    .offset(y: model.toastPopped ? 0 : 10)
                    .rotationEffect(.degrees(model.toastPopped ? 0 : -6), anchor: .bottom)
                    .animation(.spring(response: 0.38, dampingFraction: 0.55), value: model.toastPopped)
                    .allowsHitTesting(false)
            } else if model.dueCount > 0 {
                Text("\(model.dueCount) 个词想你啦")
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentColor.opacity(0.22)))
                    .allowsHitTesting(false)
            }
            Group {
                if model.hasPet && !model.frames.isEmpty {
                    SpriteView(frames: model.frames, fps: model.fps)
                        .frame(width: CompanionLayout.spriteWidth, height: CompanionLayout.spriteHeight)
                } else {
                    Image(systemName: "cat.fill")
                        .resizable().scaledToFit()
                        .frame(width: 48, height: 48)
                        .padding(10)
                        .background(Circle().fill(Color.accentColor.opacity(0.15)))
                }
            }
            .allowsHitTesting(false)
        }
        .frame(width: CompanionLayout.panelWidth, height: CompanionLayout.panelHeight, alignment: .bottom)
        .allowsHitTesting(false) // 命中由 CompanionChromeView 统一处理
    }
}

/// 俏皮一点的对话气泡（圆角 + 小三角）。
struct CompanionSpeechBubble: View {
    let text: String

    var body: some View {
        VStack(spacing: 0) {
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(nsColor: .textColor))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: CompanionLayout.panelWidth - 8)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.96))
                        .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                )
            // 指向伙伴的小三角
            Triangle()
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.96))
                .frame(width: 12, height: 7)
                .offset(y: -1)
        }
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}
