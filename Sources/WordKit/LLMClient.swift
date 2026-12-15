import Foundation

public struct LLMConfig: Codable, Sendable {
    public var baseURL: String
    public var apiKey: String
    public var model: String
    public init(baseURL: String, apiKey: String, model: String) {
        self.baseURL = baseURL; self.apiKey = apiKey; self.model = model
    }
    public var isConfigured: Bool { !baseURL.isEmpty && !apiKey.isEmpty && !model.isEmpty }
}

public enum LLMError: Error, Equatable {
    case notConfigured, badResponse, http(Int), emptyContent
}

public struct LLMClient: Sendable {
    private let config: LLMConfig
    private let session: URLSession

    public init(config: LLMConfig, session: URLSession = .shared) {
        self.config = config; self.session = session
    }

    private static let sentenceSystemPrompt = """
    你是英语学习助手。从用户给的英文句子中挑出偏难的词（CEFR B2 以上或低频词），最多 6 个，按句中顺序。只输出 JSON，不要输出任何其他文字：
    {"words":[{"term":"词典原形（lemma）","phonetic":"音标","pos":"词性缩写如 n./v./adj.","contextMeaning":"该词在这句中的中文释义","generalMeaning":"通用中文释义","relatedForms":[{"term":"同词根变体","meaning":"中文短释义"}]}]}
    term 必须是词典原形：句中若是复数、过去式、进行时等变形，一律还原（measurements→measurement，approved→approve）。
    每个词的 relatedForms 最多 4 条，只给常见屈折/派生（如 measurement→measurements/measured），不要近义词或短语；没有合适的就 []。不要把 term 自己再放进 relatedForms。
    """

    private static let wordSystemPrompt = """
    你是英语学习助手。给出用户所查英文单词的词典原形、音标、词性、中文释义。只输出 JSON，不要输出任何其他文字：
    {"words":[{"term":"词典原形（lemma）","phonetic":"音标","pos":"词性缩写","contextMeaning":"中文释义","generalMeaning":"通用中文释义","relatedForms":[{"term":"同词根变体","meaning":"中文短释义"}]}]}
    term 必须是词典原形：用户若输入复数、过去式、进行时等变形，一律还原（measurements→measurement，approved→approve）。音标和释义按原形给出。
    relatedForms 最多 4 条，只给常见屈折/派生，不要近义词或短语；没有合适的就 []。不要把 term 自己再放进 relatedForms。若用户输入的不是原形，把用户原词列入 relatedForms。
    """

    public func extract(fromSentence sentence: String) async throws -> [CaptureCandidate] {
        try await chat(system: Self.sentenceSystemPrompt, user: sentence)
    }

    public func define(term: String) async throws -> CaptureCandidate {
        let words = try await chat(system: Self.wordSystemPrompt, user: term)
        guard var first = words.first else { throw LLMError.emptyContent }
        first.relatedForms = RelatedForms.attachingQueriedForm(
            first.relatedForms, queried: term, lemma: first.term
        )
        return first
    }

    public func testConnection() async throws -> Bool {
        _ = try await chat(system: "只输出 JSON：{\"words\":[]}", user: "ping")
        return true
    }

    private func chat(system: String, user: String) async throws -> [CaptureCandidate] {
        guard config.isConfigured else { throw LLMError.notConfigured }
        let base = config.baseURL.hasSuffix("/") ? String(config.baseURL.dropLast()) : config.baseURL
        guard let url = URL(string: base + "/chat/completions") else { throw LLMError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30
        let body: [String: Any] = [
            "model": config.model,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user],
            ],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LLMError.badResponse }
        guard http.statusCode == 200 else { throw LLMError.http(http.statusCode) }
        guard
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = obj["choices"] as? [[String: Any]],
            let message = choices.first?["message"] as? [String: Any],
            let content = message["content"] as? String
        else { throw LLMError.badResponse }
        return try Self.parseCandidates(content)
    }

    static func parseCandidates(_ content: String) throws -> [CaptureCandidate] {
        var text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            text = text.replacingOccurrences(of: "```json", with: "")
            text = text.replacingOccurrences(of: "```", with: "")
        }
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") else {
            throw LLMError.badResponse
        }
        let json = String(text[start...end])
        struct Envelope: Decodable { let words: [CaptureCandidate] }
        let words = try JSONDecoder().decode(Envelope.self, from: Data(json.utf8)).words
        return words.map { c in
            var copy = c
            copy.term = c.term.trimmingCharacters(in: .whitespacesAndNewlines)
            copy.relatedForms = RelatedForms.sanitize(c.relatedForms, primaryTerm: copy.term)
            return copy
        }
    }
}
