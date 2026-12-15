import Foundation
import Testing
@testable import WordKit

final class MockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (response, data) = try Self.handler!(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
    override func stopLoading() {}
}

@Suite(.serialized) struct LLMClientTests {
    let client: LLMClient

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        client = LLMClient(
            config: LLMConfig(baseURL: "https://api.example.com/v1", apiKey: "sk-test", model: "test-model"),
            session: URLSession(configuration: config)
        )
    }

    private func mockResponse(content: String, status: Int = 200) {
        MockURLProtocol.handler = { request in
            #expect(request.url?.path == "/v1/chat/completions")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
            let encodedContent = String(data: try! JSONEncoder().encode(content), encoding: .utf8)!
            let body = """
            {"choices":[{"message":{"content":\(encodedContent)}}]}
            """
            return (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
    }

    @Test func testExtractFromSentence() async throws {
        mockResponse(content: #"{"words":[{"term":"deprecated","phonetic":"/ˈdeprəkeɪtɪd/","pos":"adj.","contextMeaning":"弃用的","generalMeaning":"不推荐"}]}"#)
        let candidates = try await client.extract(fromSentence: "This package has been deprecated.")
        #expect(candidates.count == 1)
        #expect(candidates[0].term == "deprecated")
        #expect(candidates[0].contextMeaning == "弃用的")
    }

    @Test func testStripsCodeFences() async throws {
        mockResponse(content: "```json\n{\"words\":[{\"term\":\"identity\",\"phonetic\":\"\",\"pos\":\"n.\",\"contextMeaning\":\"身份\",\"generalMeaning\":\"身份\"}]}\n```")
        let candidates = try await client.extract(fromSentence: "new identity packages")
        #expect(candidates[0].term == "identity")
    }

    @Test func testDefineSingleWord() async throws {
        mockResponse(content: #"{"words":[{"term":"concise","phonetic":"/kənˈsaɪs/","pos":"adj.","contextMeaning":"简洁的","generalMeaning":"简洁的"}]}"#)
        let c = try await client.define(term: "concise")
        #expect(c.term == "concise")
        #expect(c.relatedForms.isEmpty)
    }

    @Test func testDefineAttachesQueriedInflection() async throws {
        mockResponse(content: #"{"words":[{"term":"measurement","phonetic":"","pos":"n.","contextMeaning":"测量","generalMeaning":"测量","relatedForms":[{"term":"measured","meaning":"测量过的"}]}]}"#)
        let c = try await client.define(term: "measurements")
        #expect(c.term == "measurement")
        #expect(c.relatedForms.map(\.term) == ["measurements", "measured"])
    }

    @Test func testParseSanitizesRelatedForms() throws {
        let content = #"{"words":[{"term":"approval","phonetic":"","pos":"n.","contextMeaning":"批准","generalMeaning":"批准","relatedForms":[{"term":"approval","meaning":"自身"},{"term":"approved","meaning":"经审批的"},{"term":"approve","meaning":"批准"},{"term":"approving","meaning":"多出"}]}]}"#
        let words = try LLMClient.parseCandidates(content)
        #expect(words[0].relatedForms.map(\.term) == ["approved", "approve", "approving"])
    }

    @Test func testHTTPErrorThrows() async {
        mockResponse(content: "{}", status: 401)
        await #expect(throws: LLMError.http(401)) {
            _ = try await client.define(term: "x")
        }
    }

    @Test func testNotConfiguredThrows() async {
        let empty = LLMClient(config: LLMConfig(baseURL: "", apiKey: "", model: ""))
        await #expect(throws: LLMError.notConfigured) {
            _ = try await empty.define(term: "x")
        }
    }
}
