import Foundation
import FSRS

public struct Scheduler: Sendable {
    private let fsrs: FSRS

    public init(retention: Double = 0.9) {
        self.fsrs = FSRS(parameters: FSRSParameters(requestRetention: retention, w: FSRSDefaults.defaultWv6))
    }

    public func newCard() -> Card {
        FSRSDefaults().createEmptyCard()
    }

    public struct Outcome: Sendable {
        public let card: Card
        public let entry: ReviewEntry
        public let status: WordStatus
        public let isLeech: Bool
    }

    public func review(
        wordId: Int64, card: Card, rating: Int,
        recentRatings: [Int], now: Date = Date()
    ) throws -> Outcome {
        let grade: Rating = switch rating {
        case 1: .again
        case 2: .hard
        default: .good
        }
        let result = try fsrs.next(card: card, now: now, grade: grade)
        let updated = result.card
        let lastThree = (recentRatings + [rating]).suffix(3)
        let graduated = updated.state == .review
            && updated.scheduledDays >= 21
            && lastThree.count == 3 && lastThree.allSatisfy { $0 == 3 }
        let entry = ReviewEntry(
            wordId: wordId, rating: rating, reviewedAt: now,
            scheduledDays: updated.scheduledDays
        )
        return Outcome(
            card: updated, entry: entry,
            status: graduated ? .graduated : .learning,
            isLeech: updated.lapses >= 4
        )
    }
}
