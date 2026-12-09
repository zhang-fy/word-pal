import AppKit
import ServiceManagement
import SwiftUI
import WordKit

@MainActor
final class SettingsController {
    static let shared = SettingsController()
    private var window: NSWindow?
    private let general = GeneralSettingsViewModel()
    private let llm = LLMSettingsViewModel()
    private let pet = PetSettingsViewModel()

    func show() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 460),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false
            )
            w.title = "设置"
            // 与词库/Capture/Review 一致：controller 强持有窗口，关闭仅 orderOut，避免 over-release
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(general: general, llm: llm, pet: pet))
            w.center()
            window = w
        }
        general.reload()
        llm.reload()
        pet.reload()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct SettingsView: View {
    @ObservedObject var general: GeneralSettingsViewModel
    @ObservedObject var llm: LLMSettingsViewModel
    @ObservedObject var pet: PetSettingsViewModel

    var body: some View {
        TabView {
            GeneralSettingsTab(viewModel: general).tabItem { Label("通用", systemImage: "gear") }
            LLMSettingsTab(viewModel: llm).tabItem { Label("LLM", systemImage: "brain") }
            PetSettingsTab(viewModel: pet).tabItem { Label("宠物", systemImage: "pawprint") }
        }
        .frame(width: 560, height: 460)
    }
}

// 环境修正：本机 CLT 缺 SwiftUIMacros，@State 不可用；表单本地状态放入 @Published ViewModel。
@MainActor
final class GeneralSettingsViewModel: ObservableObject {
    @Published var mode: ReminderMode
    @Published var dailyLimit: Int
    @Published var batchSize: Int
    @Published var retention: Double
    @Published var prefill: Bool
    @Published var hotkey: Int
    /// 开机启动（SMAppService）；CLT 无 @State，状态放 ViewModel。
    @Published var launchAtLogin: Bool

    init() {
        let s = AppState.shared.settings
        mode = s.reminderMode
        dailyLimit = s.dailyNewLimit
        batchSize = s.batchSize
        retention = s.retention
        prefill = s.clipboardPrefill
        hotkey = s.hotkeyPreset
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func reload() {
        let s = AppState.shared.settings
        mode = s.reminderMode
        dailyLimit = s.dailyNewLimit
        batchSize = s.batchSize
        retention = s.retention
        prefill = s.clipboardPrefill
        hotkey = s.hotkeyPreset
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            // 用户拒绝/未批准等：回读系统真实状态
            launchAtLogin = SMAppService.mainApp.status == .enabled
            return
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct GeneralSettingsTab: View {
    @ObservedObject var viewModel: GeneralSettingsViewModel

    var body: some View {
        Form {
            Picker("提醒模式", selection: $viewModel.mode) {
                ForEach(ReminderMode.allCases) { Text($0.label).tag($0) }
            }
            .onChange(of: viewModel.mode) { _, new in
                AppState.shared.settings.reminderMode = new
                CompanionPanelController.shared.updateVisibility()
            }
            Picker("存词快捷键", selection: $viewModel.hotkey) {
                ForEach(Array(HotKeyManager.presets.enumerated()), id: \.offset) { i, p in
                    Text(p.label).tag(i)
                }
            }
            .onChange(of: viewModel.hotkey) { _, new in
                AppState.shared.settings.hotkeyPreset = new
                HotKeyManager.shared.apply(preset: new)
            }
            Stepper("每日新词上限：\(viewModel.dailyLimit)", value: $viewModel.dailyLimit, in: 1...50)
                .onChange(of: viewModel.dailyLimit) { _, new in AppState.shared.settings.dailyNewLimit = new }
            Stepper("每次复习词数：\(viewModel.batchSize)", value: $viewModel.batchSize, in: 1...20)
                .onChange(of: viewModel.batchSize) { _, new in AppState.shared.settings.batchSize = new }
            VStack(alignment: .leading) {
                Text("目标记忆保持率：\(Int(viewModel.retention * 100))%")
                Slider(value: $viewModel.retention, in: 0.7...0.97, step: 0.01)
                    .onChange(of: viewModel.retention) { _, new in AppState.shared.settings.retention = new }
            }
            Toggle("快捷键唤起时预填剪贴板英文", isOn: $viewModel.prefill)
                .onChange(of: viewModel.prefill) { _, new in AppState.shared.settings.clipboardPrefill = new }
            Toggle("开机启动", isOn: $viewModel.launchAtLogin)
                .onChange(of: viewModel.launchAtLogin) { _, new in
                    viewModel.setLaunchAtLogin(new)
                }
        }
        .padding()
    }
}

@MainActor
final class LLMSettingsViewModel: ObservableObject {
    @Published var baseURL: String
    @Published var model: String
    @Published var apiKey: String
    @Published var testResult = ""

    init() {
        let s = AppState.shared.settings
        baseURL = s.llmBaseURL
        model = s.llmModel
        apiKey = s.llmAPIKey
    }

    func reload() {
        let s = AppState.shared.settings
        baseURL = s.llmBaseURL
        model = s.llmModel
        apiKey = s.llmAPIKey
        testResult = ""
    }

    func testConnection() {
        testResult = "测试中…"
        Task {
            do {
                _ = try await AppState.shared.llm.testConnection()
                testResult = "✅ 连接成功"
            } catch {
                testResult = "❌ \(error)"
            }
        }
    }
}

struct LLMSettingsTab: View {
    @ObservedObject var viewModel: LLMSettingsViewModel

    var body: some View {
        Form {
            TextField("Base URL（如 https://api.deepseek.com/v1）", text: $viewModel.baseURL)
                .onChange(of: viewModel.baseURL) { _, new in AppState.shared.settings.llmBaseURL = new }
            TextField("模型（如 deepseek-chat）", text: $viewModel.model)
                .onChange(of: viewModel.model) { _, new in AppState.shared.settings.llmModel = new }
            SecureField("API Key（存 Keychain）", text: $viewModel.apiKey)
                .onChange(of: viewModel.apiKey) { _, new in AppState.shared.settings.llmAPIKey = new }
            HStack {
                Button("测试连接") { viewModel.testConnection() }
                Text(viewModel.testResult).font(.caption)
            }
            Text("兼容 OpenAI 接口：DeepSeek / 通义 / OpenAI 等均可。只发送你主动提交的词或句。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
    }
}

@MainActor
final class PetSettingsViewModel: ObservableObject {
    @Published var importError = ""
    @Published var selectedPetId: String?
    /// 设置页列表 idle 预览帧（按 pack.id）；避免在 View.body 里反复解码 spritesheet。
    @Published var previewFrames: [String: [CGImage]] = [:]
    static let previewFPS: Double = 6

    init() {
        selectedPetId = AppState.shared.settings.selectedPetId
        reloadPreviews()
    }

    func reload() {
        importError = ""
        selectedPetId = AppState.shared.settings.selectedPetId
        AppState.shared.refresh()
        reloadPreviews()
    }

    func reloadPreviews() {
        var map: [String: [CGImage]] = [:]
        for pack in AppState.shared.pets {
            map[pack.id] = (try? AppState.shared.petLibrary.frames(pack: pack, state: .idle)) ?? []
        }
        previewFrames = map
    }

    func selectPet(_ id: String) {
        AppState.shared.settings.selectedPetId = id
        selectedPetId = id
        CompanionPanelController.shared.refreshFrames()
    }

    func importPack() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            importURL(url)
        }
    }

    func importURL(_ url: URL) {
        importError = ""
        let dest = AppState.shared.petLibrary.directory
            .appendingPathComponent(url.deletingPathExtension().lastPathComponent)
        do {
            if url.pathExtension == "zip" {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                process.arguments = ["-xk", url.path, dest.path]
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    throw NSError(
                        domain: "WordPal.PetImport",
                        code: Int(process.terminationStatus),
                        userInfo: [NSLocalizedDescriptionKey: "解压失败（ditto 退出码 \(process.terminationStatus)）"]
                    )
                }
            } else {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: url, to: dest)
            }
            _ = try AppState.shared.petLibrary.validate(directory: dest)
            AppState.shared.refresh()
            reloadPreviews()
            CompanionPanelController.shared.refreshFrames()
        } catch {
            importError = "导入失败：\(error)"
            try? FileManager.default.removeItem(at: dest)
        }
    }
}

struct PetSettingsTab: View {
    @ObservedObject private var state = AppState.shared
    @ObservedObject var viewModel: PetSettingsViewModel

    var body: some View {
        VStack(alignment: .leading) {
            List(state.pets) { pack in
                HStack(spacing: 12) {
                    if let frames = viewModel.previewFrames[pack.id], !frames.isEmpty {
                        SpriteView(frames: frames, fps: PetSettingsViewModel.previewFPS)
                            .frame(width: 48, height: 52)
                    }
                    VStack(alignment: .leading) {
                        Text(pack.displayName).bold()
                        Text(pack.description).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if viewModel.selectedPetId == pack.id {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("选用") { viewModel.selectPet(pack.id) }
                    }
                }
            }
            if !viewModel.importError.isEmpty {
                Text(viewModel.importError).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Button("导入宠物包…") { viewModel.importPack() }
                Button("打开宠物目录") { NSWorkspace.shared.open(state.petLibrary.directory) }
            }
            Text("支持 petdex.dev 下载的宠物包（文件夹或 zip），v1/v2 精灵图自动识别。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .dropDestination(for: URL.self) { urls, _ in
            for url in urls { viewModel.importURL(url) }
            return true
        }
    }
}
