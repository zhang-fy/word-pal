import Foundation
import Testing
@testable import WordKit

struct ModelsTests {
    @Test func testNewWordDefaults() {
        let w = Word(term: "deprecated")
        #expect(w.term == "deprecated")
        #expect(w.status == .learning)
        #expect(w.leechCount == 0)
        #expect(!w.needsDefinition)
        #expect(w.sentence == "")
    }

    @Test func testCandidateDecoding() throws {
        let json = """
        {"term":"identity","phonetic":"/aɪˈdentəti/","pos":"n.","contextMeaning":"身份；标识","generalMeaning":"身份"}
        """.data(using: .utf8)!
        let c = try JSONDecoder().decode(CaptureCandidate.self, from: json)
        #expect(c.term == "identity")
        #expect(c.pos == "n.")
        #expect(c.id == "identity")
    }

    @Test func testWordStatusRawValues() {
        #expect(WordStatus.learning.rawValue == "learning")
        #expect(WordStatus.graduated.rawValue == "graduated")
        #expect(WordStatus.archived.rawValue == "archived")
    }
}
