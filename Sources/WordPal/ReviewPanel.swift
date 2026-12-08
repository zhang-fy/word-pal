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
    @Published var flipped = false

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
        }
    }
}

@MainActor
final class ReviewPanelController {
    static let shared = ReviewPanelController()
    let viewModel = ReviewViewModel()
    private var panel: NSPanel?
    private var dismissTimer: Timer?

    func show(items: [(Word, Card)]) {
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
            panel = p
        }
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            let size = panel!.frame.size
            panel!.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.maxY - size.height - 100))
        }
        panel?.makeKeyAndOrderFront(nil)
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
