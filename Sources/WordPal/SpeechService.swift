import AVFoundation
import SwiftUI

/// 系统朗读：只读单词 term，音色/语速来自 AppSettings。
@MainActor
final class SpeechService {
    static let shared = SpeechService()

    private let synthesizer = AVSpeechSynthesizer()
    private static let previewSample = "example"
    private var cachedEnglishVoices: [VoiceOption]?

    struct VoiceOption: Identifiable, Hashable {
        let id: String
        let name: String
        let language: String
        var label: String { "\(name) (\(language))" }
    }

    func availableEnglishVoices() -> [VoiceOption] {
        if let cachedEnglishVoices { return cachedEnglishVoices }
        let voices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix("en") }
            .sorted { lhs, rhs in
                if lhs.language != rhs.language { return lhs.language < rhs.language }
                return lhs.name < rhs.name
            }
            .map { VoiceOption(id: $0.identifier, name: $0.name, language: $0.language) }
        cachedEnglishVoices = voices
        return voices
    }

    /// 空 identifier 或已失效时：优先 Karen (en-AU) → 其它 en-AU → en-US → 任一 en。
    func resolvedVoice(identifier: String?) -> AVSpeechSynthesisVoice? {
        let options = availableEnglishVoices()
        if let identifier, !identifier.isEmpty,
           let match = options.first(where: { $0.id == identifier }),
           let voice = AVSpeechSynthesisVoice(identifier: match.id) {
            return voice
        }
        return defaultEnglishVoice(from: options)
    }

    /// 「自动」默认音色：Karen / en-AU，没有再退回美音或任意英文。
    func defaultEnglishVoice(from options: [VoiceOption]? = nil) -> AVSpeechSynthesisVoice? {
        let list = options ?? availableEnglishVoices()
        if let karen = list.first(where: {
            $0.name.compare("Karen", options: [.caseInsensitive]) == .orderedSame
                && $0.language.lowercased().hasPrefix("en-au")
        }), let voice = AVSpeechSynthesisVoice(identifier: karen.id) {
            return voice
        }
        if let au = list.first(where: { $0.language.lowercased().hasPrefix("en-au") }),
           let voice = AVSpeechSynthesisVoice(identifier: au.id) {
            return voice
        }
        if let us = list.first(where: { $0.language.lowercased().hasPrefix("en-us") }),
           let voice = AVSpeechSynthesisVoice(identifier: us.id) {
            return voice
        }
        if let first = list.first {
            return AVSpeechSynthesisVoice(identifier: first.id)
        }
        return nil
    }

    func speak(_ term: String) {
        let text = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stop()
        let utterance = AVSpeechUtterance(string: text)
        let settings = AppState.shared.settings
        utterance.voice = resolvedVoice(identifier: settings.speechVoiceIdentifier)
        utterance.rate = settings.speechRate
        synthesizer.speak(utterance)
    }

    func preview() {
        speak(Self.previewSample)
    }

    func stop() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }
}

/// 词条旁小喇叭；空词禁用。
struct SpeakTermButton: View {
    let term: String

    var body: some View {
        Button {
            SpeechService.shared.speak(term)
        } label: {
            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(canSpeak ? WordPalTheme.forest : WordPalTheme.inkMuted.opacity(0.45))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSpeak)
        .help("朗读单词")
        .accessibilityLabel("朗读 \(term)")
    }

    private var canSpeak: Bool {
        !term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
