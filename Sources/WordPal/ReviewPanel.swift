import AppKit
import SwiftUI
import WordKit
import FSRS

extension Notification.Name {
    static let wordpalReviewFinished = Notification.Name("wordpalReviewFinished")
    static let wordpalSnooze = Notification.Name("wordpalSnooze")
    static let wordpalRequestReview = Notification.Name("wordpalRequestReview")
    static let wordpalDueChanged = Notification.Name("wordpalDueChanged")
}

@MainActor
final class ReviewViewModel: ObservableObject {
    @Published var items: [(Word, Card)] = []
    @Published var index = 0
    @Published var flipped = false {
        didSet {
            // 翻面属于用户操作：重置 60s 无操作自动收起计时（覆盖空格与按钮两条路径）
            if flipped { ReviewPanelController.shared.resetDismissTimer() }
        }
    }

    var current: (Word, Card)? { items.indices.contains(index) ? items[index] : nil }
    var isLeech: Bool { (current?.0.leechCount ?? 0) >= 4 }

    func rate(_ rating: Int) {
        guard let (word, card) = current else { return }
        let store = AppState.shared.store
        let recent = (try? store.recentRatings(wordId: word.id, limit: 5)) ?? []
        guard let outcome = try? AppState.shared.scheduler.review(
            wordId: word.id, card: card, rating: rating, recentRatings: recent
        ) else { return }
        try? store.saveReview(wordId: word.id, card: outcome.card, entry: outcome.entry,
                              status: outcome.status, leechCount: outcome.card.lapses)
        flipped = false
        if index + 1 >= items.count {
            NotificationCenter.default.post(name: .wordpalReviewFinished, object: items.count)
            ReviewPanelController.shared.close()
            AppState.shared.refresh()
        } else {
            index += 1
            ReviewPanelController.shared.resetDismissTimer()
        }
    }
}

@MainActor
final class ReviewPanelController: NSObject, NSWindowDelegate {
    static let shared = ReviewPanelController()
    let viewModel = ReviewViewModel()
    private var panel: NSPanel?
    private var dismissTimer: Timer?

    /// 面板当前是否可见（tick 自动弹守卫用）
    var isVisible: Bool { panel?.isVisible ?? false }

    /// userInitiated：主动路径（伙伴点击/菜单栏"开始复习"）makeKey 可直接键盘操作；
    /// 自动弹（tick）只 orderFront 不抢键盘焦点，用户点击面板后才成为 key window。
    func show(items: [(Word, Card)], userInitiated: Bool) {
        guard !items.isEmpty else { return }
        viewModel.items = items
        viewModel.index = 0
        viewModel.flipped = false
        if panel == nil {
            let p = KeyablePanel(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 300),
                styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
                backing: .buffered, defer: false
            )
            p.title = "复习"
            p.level = .floating
            p.isFloatingPanel = true
            p.hidesOnDeactivate = false
            // 沿用存词面板的携带修复：closable 面板点关闭按钮后不释放，避免悬垂指针
            p.isReleasedWhenClosed = false
            // 沿用存词面板的携带修复：跨 Space 跟随，全屏辅助可见
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.contentView = NSHostingView(rootView: ReviewView(viewModel: viewModel))
            p.delegate = self
            // 沿用存词面板先例：长原句/leech 提示触发内容增高 resize 时重算位置，保持屏幕中上方
            NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification, object: p, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let p = self.panel else { return }
                    self.reposition(p)
                }
            }
            panel = p
        }
        if let p = panel { reposition(p) }
        if userInitiated {
            panel?.makeKeyAndOrderFront(nil)
        } else {
            panel?.orderFrontRegardless()
        }
        resetDismissTimer()
    }

    private func reposition(_ p: NSPanel) {
        guard let screen = p.screen ?? NSScreen.main else { return }
        let f = screen.visibleFrame
        let size = p.frame.size
        p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 100))
    }

    /// 重置 60s 无操作自动收起计时；show/翻面/评分推进均视为操作。
    /// fileprivate 以便同文件的 ReviewViewModel 在翻面 didSet 中调用。
    fileprivate func resetDismissTimer() {
        dismissTimer?.invalidate()
        dismissTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { _ in
            Task { @MainActor in
                NotificationCenter.default.post(name: .wordpalSnooze, object: nil)
                ReviewPanelController.shared.close()
            }
        }
    }

    func close() {
        dismissTimer?.invalidate()
        panel?.orderOut(nil)
    }

    /// 携带修复（T9 审查裁决）：点红点关窗统一走 close() 清理 dismissTimer，再发顺延，
    /// 避免计时器残留最长 60s 后补发 wordpalSnooze。
    func windowWillClose(_ notification: Notification) {
        close()
        NotificationCenter.default.post(name: .wordpalSnooze, object: nil)
    }
}

/// 能接收键盘的浮动面板：空格翻面 / 1·2·3 自评 / Esc 顺延
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) {
        let vm = ReviewPanelController.shared.viewModel
        switch event.charactersIgnoringModifiers {
        case " ": vm.flipped = true
        case "1": if vm.flipped { vm.rate(1) }
        case "2": if vm.flipped { vm.rate(2) }
        case "3": if vm.flipped { vm.rate(3) }
        case "\u{1b}":
            NotificationCenter.default.post(name: .wordpalSnooze, object: nil)
            ReviewPanelController.shared.close()
        default: super.keyDown(with: event)
        }
    }
}

struct ReviewView: View {
    @ObservedObject var viewModel: ReviewViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let (word, _) = viewModel.current {
                HStack {
                    Text("第 \(viewModel.index + 1) / \(viewModel.items.count) 个")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("稍后（Esc）") {
                        NotificationCenter.default.post(name: .wordpalSnooze, object: nil)
                        ReviewPanelController.shared.close()
                    }.buttonStyle(.plain).font(.caption)
                }
                ProgressView(value: Double(viewModel.index), total: Double(viewModel.items.count))
                if viewModel.isLeech {
                    Label("难词：试试结合原句语境或词根来记", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
                Text(word.term).font(.largeTitle).bold()
                Text(word.phonetic).font(.callout).foregroundStyle(.secondary)
                if viewModel.flipped {
                    Text("\(word.pos) \(word.contextMeaning)").font(.title3)
                    if !word.sentence.isEmpty {
                        Text(word.sentence).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("不认识（1）") { viewModel.rate(1) }
                        Button("模糊（2）") { viewModel.rate(2) }
                        Button("认识（3）") { viewModel.rate(3) }.keyboardShortcut(.defaultAction)
                    }
                } else {
                    Text("心里想意思，再翻面核对").font(.caption).foregroundStyle(.secondary)
                    Button("显示释义（空格）") { viewModel.flipped = true }
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(16)
        .frame(width: 420)
    }
}
