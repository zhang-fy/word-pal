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
                contentRect: NSRect(x: 0, y: 0, width: 640, height: 520),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered, defer: false
            )
            w.title = "词库"
            // 与 CapturePanel/ReviewPanel 一致：controller 强持有窗口，关闭仅 orderOut，避免 close 额外 release 造成 over-release
            w.isReleasedWhenClosed = false
            WordPalTheme.applyLightAppearance(to: w)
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
        VStack(alignment: .leading, spacing: 14) {
            WordPalSectionHeader(title: "词库")

            HStack(spacing: 10) {
                TextField("搜索单词或释义…", text: $viewModel.search)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 14))
                Text("\(filtered.count) 词")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(WordPalTheme.inkMuted)
                    .fixedSize()
            }

            if filtered.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(filtered) { word in
                            wordRow(word)
                        }
                    }
                    .padding(.bottom, 4)
                }
            }
        }
        .padding(18)
        .frame(minWidth: 560, minHeight: 420)
        .wordPalPanelChrome()
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 40)
            Text(viewModel.search.isEmpty ? "还没有生词" : "没有匹配的单词")
                .font(.callout.weight(.medium))
                .foregroundStyle(WordPalTheme.ink)
            Text(viewModel.search.isEmpty ? "用快捷键存入第一个词吧" : "试试别的关键词")
                .font(.caption)
                .foregroundStyle(WordPalTheme.inkMuted)
            Spacer(minLength: 40)
        }
        .frame(maxWidth: .infinity)
    }

    private func wordRow(_ word: Word) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(word.term)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(WordPalTheme.ink)
                    Text(word.phonetic)
                        .font(.caption)
                        .foregroundStyle(WordPalTheme.inkMuted)
                    SpeakTermButton(term: word.term)
                    if word.leechCount >= 4 {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(WordPalTheme.amber)
                            .help("难词")
                    }
                    if word.needsDefinition {
                        Text("待补全")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(WordPalTheme.amber)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(WordPalTheme.amberSoft))
                    }
                }
                Text("\(word.pos) \(word.contextMeaning)")
                    .font(.callout)
                    .foregroundStyle(WordPalTheme.ink.opacity(0.85))
                if !word.sentence.isEmpty {
                    Text(word.sentence)
                        .font(.caption)
                        .foregroundStyle(WordPalTheme.inkMuted)
                        .lineLimit(2)
                }
                if word.status != .archived, let due = state.dueByWordId[word.id] {
                    Text(nextReviewLabel(due: due, status: word.status))
                        .font(.caption2)
                        .foregroundStyle(WordPalTheme.inkMuted)
                }
            }
            Spacer(minLength: 8)
            statusBadge(word.status)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(WordPalTheme.paperRaised)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(WordPalTheme.paperLine.opacity(0.7), lineWidth: 1)
                )
        )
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

    private func nextReviewLabel(due: Date, status: WordStatus) -> String {
        let now = Date()
        if status == .graduated {
            return "抽查 \(Self.formatDue(due, now: now))"
        }
        if due <= now {
            return "下次复习：已到期"
        }
        return "下次复习 \(Self.formatDue(due, now: now))"
    }

    private static func formatDue(_ due: Date, now: Date) -> String {
        let cal = Calendar.current
        let time = due.formatted(date: .omitted, time: .shortened)
        if cal.isDateInToday(due) {
            let mins = max(1, Int(ceil(due.timeIntervalSince(now) / 60)))
            if due > now, mins < 60 {
                return "今天 \(time)（约 \(mins) 分钟后）"
            }
            return "今天 \(time)"
        }
        if cal.isDateInTomorrow(due) {
            return "明天 \(time)"
        }
        if cal.isDate(due, equalTo: now, toGranularity: .year) {
            let md = due.formatted(.dateTime.month().day())
            return "\(md) \(time)"
        }
        return due.formatted(date: .abbreviated, time: .shortened)
    }

    private func statusBadge(_ s: WordStatus) -> some View {
        Text(statusLabel(s))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(statusForeground(s))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(statusBackground(s)))
    }

    private func statusLabel(_ s: WordStatus) -> String {
        switch s {
        case .learning: "学习中"
        case .graduated: "已掌握"
        case .archived: "已归档"
        }
    }

    private func statusForeground(_ s: WordStatus) -> Color {
        switch s {
        case .learning: WordPalTheme.forest
        case .graduated: WordPalTheme.inkMuted
        case .archived: WordPalTheme.amber
        }
    }

    private func statusBackground(_ s: WordStatus) -> Color {
        switch s {
        case .learning: WordPalTheme.forestSoft
        case .graduated: WordPalTheme.paperLine.opacity(0.55)
        case .archived: WordPalTheme.amberSoft
        }
    }
}
