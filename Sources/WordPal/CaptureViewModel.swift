import Foundation
import AppKit
import WordKit

@MainActor
final class CaptureViewModel: ObservableObject {
    enum Phase { case idle, loading, error(String), candidates }
    @Published var input = ""
    @Published var phase: Phase = .idle
    @Published var candidates: [CaptureCandidate] = []
    @Published var selected: Set<String> = []
    @Published var duplicates: Set<String> = []
    private var sentence = ""
    private var offlineMode = false

    func prepare() {
        input = ""
        phase = .idle
        candidates = []
        selected = []
        duplicates = []
        sentence = ""
        offlineMode = false
        if AppState.shared.settings.clipboardPrefill,
           let clip = NSPasteboard.general.string(forType: .string),
           clip.count <= 500,
           clip.range(of: "[a-zA-Z]", options: .regularExpression) != nil,
           clip.unicodeScalars.allSatisfy({ $0.value < 0x2E80 }) {
            input = clip.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    func submit() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        phase = .loading
        let isSentence = text.contains(" ")
        sentence = isSentence ? text : ""
        Task {
            do {
                let result: [CaptureCandidate]
                if isSentence {
                    result = try await AppState.shared.llm.extract(fromSentence: text)
                } else {
                    result = [try await AppState.shared.llm.define(term: text)]
                }
                // 携带修复 3：按 term 去重（保持顺序），避免 ForEach id 冲突
                var seen = Set<String>()
                let unique = result.filter { seen.insert($0.term).inserted }
                candidates = unique
                selected = Set(unique.map { $0.term })
                duplicates = Set(try unique.map { $0.term }.filter {
                    try AppState.shared.store.word(forTerm: $0) != nil
                })
                offlineMode = false
                phase = .candidates
            } catch LLMError.notConfigured {
                phase = .error("尚未配置 LLM API，请先在设置中填写（或断网单词兜底见下）")
                offerOfflineFallback(text: text, isSentence: isSentence)
            } catch {
                offerOfflineFallback(text: text, isSentence: isSentence)
            }
        }
    }

    private func offerOfflineFallback(text: String, isSentence: Bool) {
        if isSentence {
            phase = .error("解析失败且整句无法离线拆分，请检查网络/设置后重试，或改为输入单个词")
        } else {
            candidates = [CaptureCandidate(term: text)]
            selected = [text]
            // 离线兜底同样标记重复词（term 有 UNIQUE 约束，confirm 会跳过）
            if (try? AppState.shared.store.word(forTerm: text)) != nil {
                duplicates = [text]
            }
            offlineMode = true
            phase = .candidates
        }
    }

    func confirm() {
        let store = AppState.shared.store
        let scheduler = AppState.shared.scheduler
        let settings = AppState.shared.settings
        var todayCount = (try? store.newWordsToday(now: Date())) ?? 0
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
        for c in candidates where selected.contains(c.term) {
            if duplicates.contains(c.term) { continue }
            var card = scheduler.newCard()
            if todayCount >= settings.dailyNewLimit {
                card.due = tomorrow
            } else {
                todayCount += 1
            }
            let word = Word(
                term: c.term, phonetic: c.phonetic, pos: c.pos,
                contextMeaning: c.contextMeaning, generalMeaning: c.generalMeaning,
                sentence: sentence, needsDefinition: offlineMode
            )
            _ = try? store.insertWord(word, card: card)
        }
        AppState.shared.refresh()
        CapturePanelController.shared.close()
    }
}
