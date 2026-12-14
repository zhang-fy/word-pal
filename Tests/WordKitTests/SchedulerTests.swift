import Foundation
import Testing
import FSRS
@testable import WordKit

@Suite struct SchedulerTests {
    let scheduler = Scheduler(retention: 0.9)
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func testNewCardFirstDueIsDelayed() {
        let created = now
        let card = scheduler.newCard(now: created)
        let expected = created.addingTimeInterval(TimeInterval(Scheduler.firstReviewDelayMinutes * 60))
        #expect(abs(card.due.timeIntervalSince(expected)) < 0.5)
        #expect(Scheduler.firstReviewDelayMinutes == 10)
    }

    @Test func testAgainSchedulesSoonerThanGood() throws {
        // swift-fsrs 中新卡（.new）评 Again 不增加 lapses（仅 review 态遗忘时 +1），
        // 故从 review 态卡开始，保持测试意图：遗忘使 lapses+1 且 Again 比 Good 更早到期。
        var card = scheduler.newCard()
        card.state = .review
        card.scheduledDays = 10
        card.stability = 10
        card.difficulty = 5 // FSRS-6 校验 difficulty ∈ [1,10]，0 会抛 invalidParam
        card.reps = 5
        let again = try scheduler.review(wordId: 1, card: card, rating: 1, recentRatings: [], now: now)
        let good = try scheduler.review(wordId: 1, card: card, rating: 3, recentRatings: [], now: now)
        #expect(again.card.due < good.card.due)
        #expect(again.entry.rating == 1)
        #expect(again.card.lapses == 1)
    }

    @Test func testGoodExtendsIntervalOverReps() throws {
        var card = scheduler.newCard()
        var due = now
        var lastInterval = 0.0
        for i in 0..<5 {
            let r = try scheduler.review(wordId: 1, card: card, rating: 3, recentRatings: Array(repeating: 3, count: i), now: due)
            card = r.card
            due = card.due
            if i >= 2 { #expect(card.scheduledDays > lastInterval) }
            lastInterval = card.scheduledDays
        }
    }

    @Test func testGraduationRequires21DaysAndThreeGoods() throws {
        var card = scheduler.newCard()
        card.state = .review
        card.scheduledDays = 30
        card.stability = 30
        card.difficulty = 5 // FSRS-6 校验 difficulty ∈ [1,10]，0 会抛 invalidParam
        card.reps = 10
        let r = try scheduler.review(wordId: 1, card: card, rating: 3, recentRatings: [3, 3], now: now)
        #expect(r.status == .graduated)
        let r2 = try scheduler.review(wordId: 1, card: card, rating: 3, recentRatings: [1, 3], now: now)
        #expect(r2.status == .learning)
    }

    @Test func testLeechAtFourLapses() throws {
        // 同上：lapses 仅在 review 态遗忘时递增，需从 review 态卡开始。
        var card = scheduler.newCard()
        card.state = .review
        card.scheduledDays = 10
        card.stability = 10
        card.difficulty = 5 // FSRS-6 校验 difficulty ∈ [1,10]，0 会抛 invalidParam
        card.reps = 5
        card.lapses = 3
        let r = try scheduler.review(wordId: 1, card: card, rating: 1, recentRatings: [], now: now)
        #expect(r.isLeech)
        #expect(r.card.lapses == 4)
    }
}
