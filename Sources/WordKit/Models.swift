import Foundation

public enum WordStatus: String, Codable, Sendable {
    case learning, graduated, archived
}

/// 复习翻面后展示的同词根变体（不入库为独立卡片）。
public struct RelatedForm: Codable, Sendable, Equatable, Hashable {
    public var term: String
    public var meaning: String

    public init(term: String, meaning: String = "") {
        self.term = term
        self.meaning = meaning
    }
}

public enum RelatedForms {
    public static let maxCount = 4

    /// 截断、去空、去与主词重复、按 term 去重（大小写不敏感）。
    public static func sanitize(_ forms: [RelatedForm], primaryTerm: String) -> [RelatedForm] {
        var seen = Set<String>()
        var out: [RelatedForm] = []
        let primary = primaryTerm.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for form in forms {
            let term = form.term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { continue }
            let key = term.lowercased()
            guard key != primary else { continue }
            guard seen.insert(key).inserted else { continue }
            let meaning = form.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(RelatedForm(term: term, meaning: meaning))
            if out.count >= maxCount { break }
        }
        return out
    }

    /// 用户查的是变形词时，把原输入补进变形列表（排在最前），再按主词做清洗。
    public static func attachingQueriedForm(
        _ forms: [RelatedForm],
        queried: String,
        lemma: String
    ) -> [RelatedForm] {
        let queriedTerm = queried.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !queriedTerm.isEmpty else { return sanitize(forms, primaryTerm: lemma) }
        var merged = forms
        if queriedTerm.lowercased() != lemma.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            merged.insert(RelatedForm(term: queriedTerm, meaning: ""), at: 0)
        }
        return sanitize(merged, primaryTerm: lemma)
    }

    public static func encodeJSON(_ forms: [RelatedForm]) -> String {
        (try? String(data: JSONEncoder().encode(forms), encoding: .utf8)) ?? "[]"
    }

    public static func decodeJSON(_ raw: String?) -> [RelatedForm] {
        guard let raw, let data = raw.data(using: .utf8),
              let forms = try? JSONDecoder().decode([RelatedForm].self, from: data) else {
            return []
        }
        return forms
    }
}

public struct Word: Identifiable, Codable, Sendable {
    public var id: Int64
    public var term: String
    public var phonetic: String
    public var pos: String
    public var contextMeaning: String
    public var generalMeaning: String
    public var sentence: String
    public var source: String
    public var status: WordStatus
    public var leechCount: Int
    public var createdAt: Date
    public var needsDefinition: Bool
    public var relatedForms: [RelatedForm]

    public init(
        id: Int64 = 0, term: String, phonetic: String = "", pos: String = "",
        contextMeaning: String = "", generalMeaning: String = "", sentence: String = "",
        source: String = "", status: WordStatus = .learning, leechCount: Int = 0,
        createdAt: Date = Date(), needsDefinition: Bool = false,
        relatedForms: [RelatedForm] = []
    ) {
        self.id = id; self.term = term; self.phonetic = phonetic; self.pos = pos
        self.contextMeaning = contextMeaning; self.generalMeaning = generalMeaning
        self.sentence = sentence; self.source = source; self.status = status
        self.leechCount = leechCount; self.createdAt = createdAt
        self.needsDefinition = needsDefinition
        self.relatedForms = relatedForms
    }
}

public struct CaptureCandidate: Identifiable, Codable, Sendable {
    public var id: String { term }
    public var term: String
    public var phonetic: String
    public var pos: String
    public var contextMeaning: String
    public var generalMeaning: String
    public var relatedForms: [RelatedForm]

    public init(term: String, phonetic: String = "", pos: String = "",
                contextMeaning: String = "", generalMeaning: String = "",
                relatedForms: [RelatedForm] = []) {
        self.term = term; self.phonetic = phonetic; self.pos = pos
        self.contextMeaning = contextMeaning; self.generalMeaning = generalMeaning
        self.relatedForms = relatedForms
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        term = try c.decode(String.self, forKey: .term)
        phonetic = try c.decodeIfPresent(String.self, forKey: .phonetic) ?? ""
        pos = try c.decodeIfPresent(String.self, forKey: .pos) ?? ""
        contextMeaning = try c.decodeIfPresent(String.self, forKey: .contextMeaning) ?? ""
        generalMeaning = try c.decodeIfPresent(String.self, forKey: .generalMeaning) ?? ""
        relatedForms = try c.decodeIfPresent([RelatedForm].self, forKey: .relatedForms) ?? []
    }
}

public struct ReviewEntry: Codable, Sendable {
    public var wordId: Int64
    public var rating: Int
    public var reviewedAt: Date
    public var scheduledDays: Double

    public init(wordId: Int64, rating: Int, reviewedAt: Date, scheduledDays: Double) {
        self.wordId = wordId; self.rating = rating
        self.reviewedAt = reviewedAt; self.scheduledDays = scheduledDays
    }
}
