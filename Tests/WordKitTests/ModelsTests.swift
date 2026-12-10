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
        #expect(c.relatedForms.isEmpty)
    }

    @Test func testCandidateDecodingRelatedForms() throws {
        let json = """
        {"term":"approval","phonetic":"","pos":"n.","contextMeaning":"批准","generalMeaning":"批准","relatedForms":[{"term":"approved","meaning":"经审批的"},{"term":"approve","meaning":"批准"},{"term":"approving","meaning":"赞成的"}]}
        """.data(using: .utf8)!
        let c = try JSONDecoder().decode(CaptureCandidate.self, from: json)
        #expect(c.relatedForms.count == 3)
        let sanitized = RelatedForms.sanitize(c.relatedForms, primaryTerm: c.term)
        #expect(sanitized.count == 2)
        #expect(sanitized.map(\.term) == ["approved", "approve"])
    }

    @Test func testRelatedFormsSanitizeDropsPrimaryAndDupes() {
        let forms = [
            RelatedForm(term: "Approval", meaning: "批准"),
            RelatedForm(term: "approved", meaning: "经审批的"),
            RelatedForm(term: "  ", meaning: "x"),
            RelatedForm(term: "Approved", meaning: "重复"),
            RelatedForm(term: "approving", meaning: "赞成的"),
        ]
        let out = RelatedForms.sanitize(forms, primaryTerm: "approval")
        #expect(out.map(\.term) == ["approved", "approving"])
    }

    @Test func testWordStatusRawValues() {
        #expect(WordStatus.learning.rawValue == "learning")
        #expect(WordStatus.graduated.rawValue == "graduated")
        #expect(WordStatus.archived.rawValue == "archived")
    }
}
