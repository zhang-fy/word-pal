import AppKit
import Foundation
import Testing
import WordKit

/// 原 /tmp/wordpal-t8-harness 30 断言，收编为正式 swift-testing（顺序依赖，整套串行）。
@Suite(.serialized) struct CaptureHarnessTests {

    @MainActor
    private func waitPhase(_ vm: CaptureViewModel) async throws {
        for _ in 0..<500 {
            if case .loading = vm.phase {
                try await Task.sleep(nanoseconds: 10_000_000)
            } else {
                return
            }
        }
        throw URLError(.timedOut)
    }

    @MainActor
    private func mockLLM(content: String) -> LLMClient {
        let encoded = String(data: try! JSONEncoder().encode(content), encoding: .utf8)!
        MockURLProtocol.handler = { request in
            let body = Data("{\"choices\":[{\"message\":{\"content\":\(encoded)}}]}".utf8)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockURLProtocol.self]
        return LLMClient(
            config: LLMConfig(baseURL: "https://api.example.com/v1", apiKey: "sk-test", model: "mock"),
            session: URLSession(configuration: cfg)
        )
    }

    @Test @MainActor
    func testCaptureFlowHarness() async throws {
        let state = AppState.shared
        let store = state.store
        let vm = CaptureViewModel()
        let sentence = "This package has been deprecated in favor of the new identity packages."

        // 0) 剪贴板预填（保存/恢复用户剪贴板）
        let oldClip = NSPasteboard.general.string(forType: .string)
        state.settings.clipboardPrefill = true
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("  hello world  ", forType: .string)
        vm.prepare()
        #expect(vm.input == "hello world")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("纯中文内容", forType: .string)
        vm.prepare()
        #expect(vm.input.isEmpty)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(String(repeating: "a", count: 501), forType: .string)
        vm.prepare()
        #expect(vm.input.isEmpty)
        state.settings.clipboardPrefill = false
        if let oldClip {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(oldClip, forType: .string)
        }

        // 1) 整句 LLM 路径：mock 返回重复 term，验证去重 + 顺序 + 重复检测
        _ = try store.insertWord(Word(term: "identity"), card: state.scheduler.newCard())
        state.llm = mockLLM(content: #"{"words":[{"term":"deprecated","phonetic":"/ˈdeprəkeɪtɪd/","pos":"v.","contextMeaning":"弃用","generalMeaning":"反对"},{"term":"identity","phonetic":"/aɪˈdentəti/","pos":"n.","contextMeaning":"身份","generalMeaning":"身份"},{"term":"deprecated","phonetic":"/dup/","pos":"v.","contextMeaning":"重复项","generalMeaning":"重复项"}]}"#)
        vm.prepare()
        vm.input = sentence
        vm.submit()
        try await waitPhase(vm)
        #expect(vm.candidates.map { $0.term } == ["deprecated", "identity"])
        #expect(vm.candidates[0].contextMeaning == "弃用")
        #expect(vm.selected == ["deprecated", "identity"])
        #expect(vm.duplicates == ["identity"])
        guard case .candidates = vm.phase else {
            Issue.record("应进入 candidates 态")
            return
        }

        // 2) confirm：重复词跳过、新词入库、句子上词、刷新+关面板
        let refreshBefore = state.refreshCount
        let closeBefore = CapturePanelController.shared.closeCount
        vm.confirm()
        let all = try store.allWords()
        #expect(all.count == 2)
        let dep = try store.word(forTerm: "deprecated")!
        #expect(dep.sentence == sentence && dep.contextMeaning == "弃用" && !dep.needsDefinition)
        #expect(state.refreshCount == refreshBefore + 1)
        #expect(CapturePanelController.shared.closeCount == closeBefore + 1)
        // 新词首次到期延迟 10 分钟：当下不应进队列，延迟后应到期
        let dueNow = try store.dueWords(now: Date(), limit: 99).map { $0.0.term }
        #expect(!dueNow.contains("deprecated"))
        let afterDelay = Date().addingTimeInterval(TimeInterval(Scheduler.firstReviewDelayMinutes * 60 + 5))
        let dueLater = try store.dueWords(now: afterDelay, limit: 99).map { $0.0.term }
        #expect(dueLater.contains("deprecated"))

        // 3) 每日上限：limit=1，今日已 2 词 → 新词 due=明天
        state.settings.dailyNewLimit = 1
        state.llm = mockLLM(content: #"{"words":[{"term":"resilient","phonetic":"/rɪˈzɪliənt/","pos":"adj.","contextMeaning":"有韧性的","generalMeaning":"有韧性的"}]}"#)
        vm.prepare()
        vm.input = "resilient"
        vm.submit()
        try await waitPhase(vm)
        #expect(vm.candidates.map { $0.term } == ["resilient"])
        vm.confirm()
        let dueNow2 = try store.dueWords(now: Date(), limit: 99).map { $0.0.term }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!
        let dueTomorrow = try store.dueWords(now: tomorrow.addingTimeInterval(60), limit: 99).map { $0.0.term }
        #expect(!dueNow2.contains("resilient") && dueTomorrow.contains("resilient"))
        #expect(try store.word(forTerm: "resilient")!.sentence.isEmpty)

        // 4) 断网兜底：单词仍可存（needsDefinition=true），整句报错
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        vm.prepare()
        vm.input = "offlineword"
        vm.submit()
        try await waitPhase(vm)
        #expect(vm.candidates.map { $0.term } == ["offlineword"])
        vm.confirm()
        #expect(try store.word(forTerm: "offlineword")!.needsDefinition)
        vm.prepare()
        vm.input = "a whole sentence fails"
        vm.submit()
        try await waitPhase(vm)
        if case .error(let msg) = vm.phase {
            #expect(msg.contains("整句无法离线拆分"))
        } else {
            Issue.record("断网整句应为 error 态")
        }

        // 5) 未配置：单词走兜底，整句报错
        state.llm = LLMClient(config: LLMConfig(baseURL: "", apiKey: "", model: ""))
        vm.prepare()
        vm.input = "unconfiguredword"
        vm.submit()
        try await waitPhase(vm)
        #expect(vm.candidates.map { $0.term } == ["unconfiguredword"])
        vm.confirm()
        #expect(try store.word(forTerm: "unconfiguredword")!.needsDefinition)

        // 5b) 离线兜底重复词：标记 duplicates 且 confirm 不重复入库
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        let before = try store.allWords().count
        vm.prepare()
        vm.input = "resilient"
        vm.submit()
        try await waitPhase(vm)
        #expect(vm.duplicates == ["resilient"])
        vm.confirm()
        #expect(try store.allWords().count == before)

        // 6) 变形词还原为原型入库；再查同一变形视为重复
        state.llm = mockLLM(content: #"{"words":[{"term":"measurement","phonetic":"/ˈmeʒəmənt/","pos":"n.","contextMeaning":"测量","generalMeaning":"测量","relatedForms":[{"term":"measured","meaning":"测量过的"}]}]}"#)
        vm.prepare()
        vm.input = "measurements"
        vm.submit()
        try await waitPhase(vm)
        #expect(vm.candidates.map { $0.term } == ["measurement"])
        #expect(vm.candidates[0].relatedForms.map(\.term).contains("measurements"))
        vm.confirm()
        #expect(try store.word(forTerm: "measurement") != nil)
        #expect(try store.word(forTerm: "measurements") == nil)
        vm.prepare()
        vm.input = "measurements"
        vm.submit()
        try await waitPhase(vm)
        #expect(vm.duplicates == ["measurement"])
        let beforeLemma = try store.allWords().count
        vm.confirm()
        #expect(try store.allWords().count == beforeLemma)

        // 7) 世代守卫回归：loading 中 prepare()，旧 Task 完成不污染新会话
        let slowEncoded = String(data: try! JSONEncoder().encode(#"{"words":[{"term":"staleword","phonetic":"/s/","pos":"n.","contextMeaning":"旧词","generalMeaning":"旧词"}]}"#), encoding: .utf8)!
        MockURLProtocol.handler = { request in
            Thread.sleep(forTimeInterval: 0.8)
            let body = Data("{\"choices\":[{\"message\":{\"content\":\(slowEncoded)}}]}".utf8)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
        }
        let slowCfg = URLSessionConfiguration.ephemeral
        slowCfg.protocolClasses = [MockURLProtocol.self]
        state.llm = LLMClient(
            config: LLMConfig(baseURL: "https://api.example.com/v1", apiKey: "sk-test", model: "mock"),
            session: URLSession(configuration: slowCfg)
        )
        vm.prepare()
        vm.input = "an old sentence in flight"
        vm.submit()
        if case .loading = vm.phase {
            #expect(true)
        } else {
            Issue.record("旧请求进入 loading")
        }
        vm.prepare()
        try await Task.sleep(nanoseconds: 1_200_000_000)
        #expect(vm.candidates.isEmpty && vm.selected.isEmpty && vm.duplicates.isEmpty)
        if case .idle = vm.phase {
            #expect(true)
        } else {
            Issue.record("旧 Task 完成后新会话仍为 idle")
        }

        // 7b) 旧整句在途 → 新单词先完成 → sentence 不错配
        vm.prepare()
        vm.input = "another old sentence in flight"
        vm.submit()
        try await Task.sleep(nanoseconds: 150_000_000)
        state.llm = mockLLM(content: #"{"words":[{"term":"freshword","phonetic":"/f/","pos":"n.","contextMeaning":"新词","generalMeaning":"新词"}]}"#)
        vm.input = "freshword"
        vm.submit()
        try await waitPhase(vm)
        #expect(vm.candidates.map { $0.term } == ["freshword"])
        vm.confirm()
        #expect(try store.word(forTerm: "freshword")!.sentence.isEmpty)
        try await Task.sleep(nanoseconds: 1_200_000_000)
        #expect(vm.candidates.map { $0.term } == ["freshword"])
        #expect(try store.word(forTerm: "staleword") == nil)

        // 6) prepare 重置
        vm.prepare()
        #expect(vm.input.isEmpty && vm.candidates.isEmpty && vm.selected.isEmpty && vm.duplicates.isEmpty)
        if case .idle = vm.phase {
            #expect(true)
        } else {
            Issue.record("prepare 后回到 idle")
        }
    }
}
