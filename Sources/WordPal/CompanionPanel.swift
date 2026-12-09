import AppKit
import SwiftUI
import WordKit

@MainActor
final class CompanionModel: ObservableObject {
    @Published var dueCount = 0
    @Published var happy = false
    @Published var hovering = false
    /// 拖动水平方向：nil 表示未在拖
    @Published var dragDirection: DragDirection?
    /// 伙伴旁短暂提示（如「暂无到期词」）
    @Published var toast: String?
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
    private var frameCache: [String: [CGImage]] = [:]
    private var happyTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var lastAnimKey: String?

    func start() {
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 140, height: 170),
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

        let chrome = CompanionChromeView(frame: NSRect(x: 0, y: 0, width: 140, height: 170))
        chrome.controller = self
        let hosting = NSHostingView(rootView: CompanionView(model: model))
        hosting.frame = chrome.bounds
        hosting.autoresizingMask = [.width, .height]
        chrome.addSubview(hosting)
        p.contentView = chrome

        let s = AppState.shared.settings
        p.setFrameOrigin(clampedOrigin(NSPoint(x: s.companionX, y: s.companionY), size: p.frame.size))
        panel = p
        refreshFrames()
        updateVisibility()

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

    /// 优先级：开心 > 拖动跑 > 悬停互动 > 到期招手 > 待机
    private var currentState: PetState {
        if model.happy { return .jumping }
        if let dir = model.dragDirection {
            return dir == .left ? .runningLeft : .runningRight
        }
        if model.hovering {
            // 悬停：有到期继续招手，否则用 waiting 互动行（空行会回退 idle）
            return model.dueCount > 0 ? .waving : .waiting
        }
        return model.dueCount > 0 ? .waving : .idle
    }

    func refreshFrames() {
        guard let pack = selectedPack else {
            model.hasPet = false
            model.frames = []
            lastAnimKey = nil
            return
        }
        model.hasPet = true
        let state = currentState
        let key = pack.id + ":" + String(state.rawValue)
        if key == lastAnimKey, !model.frames.isEmpty { return }
        lastAnimKey = key
        if let cached = frameCache[key] {
            model.frames = cached
        } else {
            let frames = (try? AppState.shared.petLibrary.frames(pack: pack, state: state)) ?? []
            frameCache[key] = frames
            model.frames = frames
        }
        model.fps = (state == .idle || state == .waiting) ? 6 : 8
    }

    func setHovering(_ on: Bool) {
        guard model.hovering != on else { return }
        model.hovering = on
        if model.dragDirection == nil, !model.happy {
            refreshFrames()
        }
    }

    func dragMoved(deltaX: CGFloat, deltaY: CGFloat) {
        guard let p = panel else { return }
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

    private func playHappy() {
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

    func showToast(_ text: String) {
        model.toast = text
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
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
        VStack(spacing: 4) {
            if let toast = model.toast {
                Text(toast)
                    .font(.caption)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Color.primary.opacity(0.12)))
                    .allowsHitTesting(false)
            } else if model.dueCount > 0 {
                Text("\(model.dueCount) 个词想你啦")
                    .font(.caption)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentColor.opacity(0.2)))
                    .allowsHitTesting(false)
            }
            Group {
                if model.hasPet && !model.frames.isEmpty {
                    SpriteView(frames: model.frames, fps: model.fps)
                        .frame(width: 96, height: 104)
                } else {
                    Image(systemName: "cat.fill")
                        .resizable().scaledToFit()
                        .frame(width: 64, height: 64)
                        .padding(16)
                        .background(Circle().fill(Color.accentColor.opacity(0.15)))
                }
            }
            .allowsHitTesting(false)
        }
        .frame(width: 140, height: 170, alignment: .bottom)
        .allowsHitTesting(false) // 命中由 CompanionChromeView 统一处理
    }
}
