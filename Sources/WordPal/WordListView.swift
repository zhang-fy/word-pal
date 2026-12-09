import AppKit
import SwiftUI
import WordKit

// 环境修正：本机 CLT 缺 SwiftUIMacros 插件，@State 宏不可用；
// 沿用仓库既有模式（CaptureViewModel/ReviewViewModel），搜索词放入 @Published ViewModel。
@MainActor
final class WordListViewModel: ObservableObject {
    @Published var search = ""
}

@MainActor
final class WordListController {
    static let shared = WordListController()
    private var window: NSWindow?
    private let viewModel = WordListViewModel()

    func show() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered, defer: false
            )
            w.title = "词库"
            // 与 CapturePanel/ReviewPanel 一致：controller 强持有窗口，关闭仅 orderOut，避免 close 额外 release 造成 over-release
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: WordListView(viewModel: viewModel))
            w.center()
            window = w
        }
        AppState.shared.refresh()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct WordListView: View {
    @ObservedObject private var state = AppState.shared
    @ObservedObject var viewModel: WordListViewModel

    var filtered: [Word] {
        viewModel.search.isEmpty ? state.words : state.words.filter {
            $0.term.localizedCaseInsensitiveContains(viewModel.search)
                || $0.contextMeaning.localizedCaseInsensitiveContains(viewModel.search)
        }
    }

    var body: some View {
        VStack(alignment: .leading) {
            TextField("搜索单词或释义…", text: $viewModel.search)
                .textFieldStyle(.roundedBorder)
                .padding([.top, .horizontal])
            List(filtered) { word in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(word.term).bold()
                            Text(word.phonetic).font(.caption).foregroundStyle(.secondary)
                            if word.leechCount >= 4 {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            }
                            if word.needsDefinition {
                                Text("待补全").font(.caption).foregroundStyle(.orange)
                            }
                        }
                        Text("\(word.pos) \(word.contextMeaning)").font(.callout)
                        if !word.sentence.isEmpty {
                            Text(word.sentence).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer()
                    Text(statusLabel(word.status)).font(.caption)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                }
                .contextMenu {
                    Button("重置进度") {
                        try? state.store.resetProgress(wordId: word.id, card: state.scheduler.newCard())
                        state.refresh()
                    }
                    if word.status == .archived {
                        Button("恢复到学习中") {
                            try? state.store.setStatus(wordId: word.id, status: .learning)
                            state.refresh()
                        }
                    } else {
                        Button("归档") {
                            try? state.store.setStatus(wordId: word.id, status: .archived)
                            state.refresh()
                        }
                    }
                    Divider()
                    Button("删除", role: .destructive) {
                        try? state.store.deleteWord(wordId: word.id)
                        state.refresh()
                    }
                }
            }
        }
    }

    private func statusLabel(_ s: WordStatus) -> String {
        switch s {
        case .learning: "学习中"
        case .graduated: "已掌握"
        case .archived: "已归档"
        }
    }
}
