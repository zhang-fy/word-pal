import AppKit
import SwiftUI
import WordKit

final class SpriteAnimator: NSView {
    private var frames: [CGImage] = []
    private var index = 0
    private var timer: Timer?
    private var fps: Double = 6

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.contentsGravity = .resizeAspect
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    isolated deinit { timer?.invalidate() }

    func setFrames(_ frames: [CGImage], fps: Double) {
        applyFrames(frames, fps: fps)
    }

    func setFramesIfNeeded(_ frames: [CGImage], fps: Double) {
        let sameCount = frames.count == self.frames.count
        let sameRefs = sameCount && zip(frames, self.frames).allSatisfy { $0 === $1 }
        if sameRefs, abs(self.fps - fps) < 0.01 { return }
        applyFrames(frames, fps: fps)
    }

    private func applyFrames(_ frames: [CGImage], fps: Double) {
        self.frames = frames
        self.fps = fps
        index = 0
        showFrame()
        timer?.invalidate()
        guard frames.count > 1 else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / fps, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.index = (self.index + 1) % self.frames.count
                self.showFrame()
            }
        }
    }

    private func showFrame() {
        layer?.contents = frames.isEmpty ? nil : frames[index]
    }
}

struct SpriteView: NSViewRepresentable {
    let frames: [CGImage]
    let fps: Double
    func makeNSView(context: Context) -> SpriteAnimator {
        let v = SpriteAnimator(frame: NSRect(x: 0, y: 0, width: CompanionLayout.spriteWidth, height: CompanionLayout.spriteHeight))
        v.setFrames(frames, fps: fps)
        return v
    }
    func updateNSView(_ nsView: SpriteAnimator, context: Context) {
        // 同引用则跳过，避免 SwiftUI 刷新时重置帧索引导致卡顿
        nsView.setFramesIfNeeded(frames, fps: fps)
    }
}
