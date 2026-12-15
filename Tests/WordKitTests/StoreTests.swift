import Foundation
import Testing
import FSRS
@testable import WordKit

@Suite struct StoreTests {
    let store: Store
    let scheduler = Scheduler()

    init() throws {
        store = try Store(path: ":memory:")
    }

    @Test func testInsertAndFetchByTerm() throws {
        let id = try store.insertWord(Word(term: "deprecated", sentence: "This package has been deprecated."), card: scheduler.newCard())
        let found = try store.word(forTerm: "deprecated")
        #expect(found?.id == id)
        #expect(found?.sentence == "This package has been deprecated.")
        #expect(try store.word(forTerm: "missing") == nil)
    }

    @Test func testAllWordsWithDue() throws {
        let now = Date()
        var card = scheduler.newCard(now: now)
        card.due = now.addingTimeInterval(600)
        _ = try store.insertWord(Word(term: "alpha"), card: card)
        let entries = try store.allWordsWithDue()
        #expect(entries.count == 1)
        #expect(entries[0].0.term == "alpha")
        #expect(abs(entries[0].1.timeIntervalSince(card.due)) < 0.5)
    }

    @Test func testDueWordsRespectsStatusAndTime() throws {
        let now = Date()
        var card = scheduler.newCard()
        card.due = now.addingTimeInterval(-60)
        let id = try store.insertWord(Word(term: "due"), card: card)
        var future = scheduler.newCard()
        future.due = now.addingTimeInterval(3600)
        _ = try store.insertWord(Word(term: "future"), card: future)
        let due = try store.dueWords(now: now, limit: 5)
        #expect(due.map { $0.0.term } == ["due"])
        try store.setStatus(wordId: id, status: .graduated)
        #expect(try store.dueWords(now: now, limit: 5).isEmpty)
    }

    @Test func testSaveReviewPersistsCardAndLog() throws {
        let now = Date()
        let id = try store.insertWord(Word(term: "identity"), card: scheduler.newCard())
        let r = try scheduler.review(wordId: id, card: scheduler.newCard(), rating: 3, recentRatings: [], now: now)
        try store.saveReview(wordId: id, card: r.card, entry: r.entry, status: r.status, leechCount: r.card.lapses)
        let ratings = try store.recentRatings(wordId: id, limit: 5)
        #expect(ratings == [3])
        // 复习后 due 应由 FSRS 推后；60 秒内不应仍到期（新卡首次延迟 10 分钟，Good 后更晚）。
        #expect(try store.dueWords(now: now.addingTimeInterval(60), limit: 5).isEmpty)
        // status / leechCount 落库
        let saved = try store.word(forTerm: "identity")
        #expect(saved?.status == r.status)
        #expect(saved?.leechCount == r.card.lapses)
        // card.json 确实更新为复习后的卡（Card: Equatable，JSON 往返无损）
        let due = try store.dueWords(now: now.addingTimeInterval(86400 * 400), limit: 5)
        #expect(due.count == 1)
        #expect(due.first?.1 == r.card)
        // 用非默认值验证 status/leechCount 真被写入（上面 good 复习的 0/learning 与默认值相同，区分度不足）
        let entry2 = ReviewEntry(wordId: id, rating: 1, reviewedAt: now.addingTimeInterval(1), scheduledDays: 0)
        try store.saveReview(wordId: id, card: r.card, entry: entry2, status: .graduated, leechCount: 2)
        let saved2 = try store.word(forTerm: "identity")
        #expect(saved2?.status == .graduated)
        #expect(saved2?.leechCount == 2)
    }

    @Test func testRecentRatingsOrderedOldestToNewest() throws {
        let id = try store.insertWord(Word(term: "order"), card: scheduler.newCard())
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        // 插入顺序为评分 1、2、3，但时间顺序是 1、3、2：
        // 验证按 reviewedAt（而非插入顺序/id）排序，且结果从旧到新。
        let inserts: [(rating: Int, offset: TimeInterval)] = [(1, 10), (2, 30), (3, 20)]
        for item in inserts {
            let entry = ReviewEntry(wordId: id, rating: item.rating,
                                    reviewedAt: base.addingTimeInterval(item.offset), scheduledDays: 0)
            try store.saveReview(wordId: id, card: scheduler.newCard(), entry: entry, status: .learning, leechCount: 0)
        }
        #expect(try store.recentRatings(wordId: id, limit: 5) == [1, 3, 2])
        // limit 截取的是【最近】的条数，返回仍从旧到新
        #expect(try store.recentRatings(wordId: id, limit: 2) == [3, 2])
    }

    @Test func testNewWordsToday() throws {
        let now = Date()
        _ = try store.insertWord(Word(term: "a", createdAt: now), card: scheduler.newCard())
        _ = try store.insertWord(Word(term: "b", createdAt: now.addingTimeInterval(-86400 * 2)), card: scheduler.newCard())
        #expect(try store.newWordsToday(now: now) == 1)
    }

    @Test func testPendingDefinitions() throws {
        let id = try store.insertWord(Word(term: "offline", needsDefinition: true), card: scheduler.newCard())
        #expect(try store.pendingDefinitions().map { $0.term } == ["offline"])
        try store.updateDefinition(wordId: id, phonetic: "/x/", pos: "n.", contextMeaning: "离线", generalMeaning: "离线")
        #expect(try store.pendingDefinitions().isEmpty)
        #expect(try store.word(forTerm: "offline")?.needsDefinition == false)
    }

    @Test func testRelatedFormsPersistAndUpdate() throws {
        let forms = [
            RelatedForm(term: "approved", meaning: "经审批的"),
            RelatedForm(term: "approve", meaning: "批准"),
            RelatedForm(term: "approving", meaning: "赞成的"),
            RelatedForm(term: "approvals", meaning: "复数"),
            RelatedForm(term: "extra", meaning: "应被截断"),
        ]
        let id = try store.insertWord(
            Word(term: "approval", contextMeaning: "批准", relatedForms: forms),
            card: scheduler.newCard()
        )
        let saved = try store.word(forTerm: "approval")
        #expect(saved?.relatedForms.count == 4)
        #expect(saved?.relatedForms.map(\.term) == ["approved", "approve", "approving", "approvals"])

        try store.updateDefinition(
            wordId: id, phonetic: "/əˈpruːvl/", pos: "n.",
            contextMeaning: "批准", generalMeaning: "批准",
            relatedForms: [RelatedForm(term: "approving", meaning: "赞成的")]
        )
        #expect(try store.word(id: id)?.relatedForms.map(\.term) == ["approving"])
    }

    @Test func testResetProgress() throws {
        let id = try store.insertWord(Word(term: "reset"), card: scheduler.newCard())
        try store.setStatus(wordId: id, status: .graduated)
        try store.resetProgress(wordId: id, card: scheduler.newCard())
        let w = try store.word(forTerm: "reset")
        #expect(w?.status == .learning)
        #expect(w?.leechCount == 0)
    }

    @Test func testSpotCheckRevivesOldGraduated() throws {
        let now = Date()
        let id = try store.insertWord(Word(term: "old"), card: scheduler.newCard())
        try store.setStatus(wordId: id, status: .graduated)
        var card = scheduler.newCard()
        card.due = now.addingTimeInterval(-86400 * 100)
        card.lastReview = now.addingTimeInterval(-86400 * 100)
        try store.saveReview(wordId: id, card: card,
                             entry: ReviewEntry(wordId: id, rating: 3, reviewedAt: now.addingTimeInterval(-86400 * 100), scheduledDays: 30),
                             status: .graduated, leechCount: 0)
        let revived = try store.spotCheckGraduated(now: now, olderThanDays: 90)
        #expect(revived == 1)
        #expect(try store.word(id: id)?.status == .learning)
        #expect(try store.dueWords(now: now, limit: 5).count == 1)
    }

    @Test func testRecentRatingsSameTimestampUsesIdDesc() throws {
        let id = try store.insertWord(Word(term: "tie"), card: scheduler.newCard())
        let ts = Date(timeIntervalSince1970: 1_800_000_000)
        // 同时间戳插入评分 1 再 2：次级 id DESC 后「最近」为 2，旧→新返回 [1, 2]
        for rating in [1, 2] {
            let entry = ReviewEntry(wordId: id, rating: rating, reviewedAt: ts, scheduledDays: 0)
            try store.saveReview(wordId: id, card: scheduler.newCard(), entry: entry, status: .learning, leechCount: 0)
        }
        #expect(try store.recentRatings(wordId: id, limit: 5) == [1, 2])
    }
}
