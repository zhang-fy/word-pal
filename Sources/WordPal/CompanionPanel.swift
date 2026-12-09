import AppKit
import SwiftUI
import WordKit

@MainActor
final class CompanionModel: ObservableObject {
    @Published var dueCount = 0
    @Published var happy = false
    @Published var frames: [CGImage] = []
    @Published var fps: Double = 6
    @Published var hasPet = false
}

@MainActor
final class CompanionPanelController: NSObject, NSWindowDelegate {
    static let shared = CompanionPanelController()
    let model = CompanionModel()
    private var panel: NSPanel?
    private var frameCache: [String: [CGImage]] = [:]
    private var happyTask: Task<Void, Never>?

    func start() {
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 140, height: 170),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        // 置顶 + 全屏辅助：与 Codex 桌宠类似，浮在普通窗口乃至全屏 App 之上
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.delegate = self
        p.contentView = NSHostingView(rootView: CompanionView(model: model))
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

    private var currentState: PetState {
        if model.happy { return .jumping }
        return model.dueCount > 0 ? .waving : .idle
    }

    func refreshFrames() {
        guard let pack = selectedPack else {
            model.hasPet = false
            model.frames = []
            return
        }
        model.hasPet = true
        let state = currentState
        let key = pack.id + ":" + String(state.rawValue)
        if let cached = frameCache[key] {
            model.frames = cached
        } else {
            let frames = (try? AppState.shared.petLibrary.frames(pack: pack, state: state)) ?? []
            frameCache[key] = frames
            model.frames = frames
        }
        model.fps = state == .idle ? 6 : 8
    }

    private func playHappy() {
        model.happy = true
        refreshFrames()
        happyTask?.cancel()
        happyTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.model.happy = false
            // 回落时取真实到期计数：复习结束仍有剩余到期词时角标/waving 应保留
            self?.model.dueCount = AppState.shared.dueCount
            self?.refreshFrames()
            self?.updateVisibility()
        }
    }

    func updateVisibility() {
        // 仅「仅菜单栏」隐藏伙伴；全屏/专注仍置顶展示（fullScreenAuxiliary）
        let hidden = AppState.shared.settings.reminderMode == .menuBarOnly
        if hidden {
            panel?.orderOut(nil)
        } else {
            ensureOnScreen()
            panel?.orderFrontRegardless()
        }
    }

    /// 坐标落在所有屏 visibleFrame 之外时钳回主屏右下。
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
}

struct CompanionView: View {
    @ObservedObject var model: CompanionModel

    var body: some View {
        VStack(spacing: 4) {
            if model.dueCount > 0 {
                Text("\(model.dueCount) 个词想你啦")
                    .font(.caption)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Color.accentColor.opacity(0.2)))
            }
            Button {
                NotificationCenter.default.post(name: .wordpalRequestReview, object: nil)
            } label: {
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
            .buttonStyle(.plain)
        }
        .frame(width: 140, height: 170, alignment: .bottom)
    }
}
