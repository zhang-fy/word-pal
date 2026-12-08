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
        let due = try store.dueWords(now: now.addingTimeInterval(86400 * 400), limit: 5)
        #expect(due.count == 1)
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

    @Test func testResetProgress() throws {
        let id = try store.insertWord(Word(term: "reset"), card: scheduler.newCard())
        try store.setStatus(wordId: id, status: .graduated)
        try store.resetProgress(wordId: id, card: scheduler.newCard())
        let w = try store.word(forTerm: "reset")
        #expect(w?.status == .learning)
        #expect(w?.leechCount == 0)
    }
}
