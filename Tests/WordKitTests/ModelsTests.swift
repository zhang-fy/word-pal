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
        #expect(sanitized.count == 3)
        #expect(sanitized.map(\.term) == ["approved", "approve", "approving"])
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

    @Test func testRelatedFormsSanitizeCapsAtFour() {
        let forms = (1...6).map { RelatedForm(term: "form\($0)", meaning: "") }
        let out = RelatedForms.sanitize(forms, primaryTerm: "lemma")
        #expect(out.count == 4)
        #expect(out.map(\.term) == ["form1", "form2", "form3", "form4"])
    }

    @Test func testAttachingQueriedFormPutsInputFirst() {
        let out = RelatedForms.attachingQueriedForm(
            [RelatedForm(term: "measured", meaning: "测量过的")],
            queried: "measurements",
            lemma: "measurement"
        )
        #expect(out.map(\.term) == ["measurements", "measured"])
    }

    @Test func testWordStatusRawValues() {
        #expect(WordStatus.learning.rawValue == "learning")
        #expect(WordStatus.graduated.rawValue == "graduated")
        #expect(WordStatus.archived.rawValue == "archived")
    }
}
