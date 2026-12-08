import Foundation

public enum WordStatus: String, Codable, Sendable {
    case learning, graduated, archived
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

    public init(
        id: Int64 = 0, term: String, phonetic: String = "", pos: String = "",
        contextMeaning: String = "", generalMeaning: String = "", sentence: String = "",
        source: String = "", status: WordStatus = .learning, leechCount: Int = 0,
        createdAt: Date = Date(), needsDefinition: Bool = false
    ) {
        self.id = id; self.term = term; self.phonetic = phonetic; self.pos = pos
        self.contextMeaning = contextMeaning; self.generalMeaning = generalMeaning
        self.sentence = sentence; self.source = source; self.status = status
        self.leechCount = leechCount; self.createdAt = createdAt
        self.needsDefinition = needsDefinition
    }
}

public struct CaptureCandidate: Identifiable, Codable, Sendable {
    public var id: String { term }
    public var term: String
    public var phonetic: String
    public var pos: String
    public var contextMeaning: String
    public var generalMeaning: String

    public init(term: String, phonetic: String = "", pos: String = "",
                contextMeaning: String = "", generalMeaning: String = "") {
        self.term = term; self.phonetic = phonetic; self.pos = pos
        self.contextMeaning = contextMeaning; self.generalMeaning = generalMeaning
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
