// T8 存词 harness 桩：仅替换 AppState / CapturePanelController；
// CaptureViewModel.swift 通过符号链接指向 Sources/WordPal 真源，避免漂移。
import Foundation
import WordKit

struct HarnessSettings {
    var clipboardPrefill = false
    var dailyNewLimit = 15
}

@MainActor
final class AppState {
    static let shared = AppState()
    let store: Store
    var settings = HarnessSettings()
    var llm = LLMClient(config: LLMConfig(baseURL: "", apiKey: "", model: ""))
    var refreshCount = 0
    var scheduler: Scheduler { Scheduler() }
    private init() {
        store = try! Store(path: NSTemporaryDirectory() + "wordpal-t8-\(UUID().uuidString).sqlite")
    }
    func refresh() { refreshCount += 1 }
}

@MainActor
final class CapturePanelController {
    static let shared = CapturePanelController()
    var closeCount = 0
    func close() { closeCount += 1 }
}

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
