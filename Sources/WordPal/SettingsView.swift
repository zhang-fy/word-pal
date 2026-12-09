import AppKit
import HotKey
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
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 520),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false
            )
            w.title = "设置"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(general: general, llm: llm, pet: pet))
            w.center()
            window = w
        }
        general.reload()
        llm.reload()
        pet.reload()
        CompanionPanelController.shared.ensureOnScreen()
        CompanionPanelController.shared.updateVisibility()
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
            CombinedSettingsTab(general: general, llm: llm)
                .tabItem { Label("设置", systemImage: "gear") }
            PetSettingsTab(viewModel: pet)
                .tabItem { Label("宠物", systemImage: "pawprint") }
        }
        .frame(width: 560, height: 520)
    }
}

// MARK: - 通用 + LLM 一页

@MainActor
final class GeneralSettingsViewModel: ObservableObject {
    @Published var mode: ReminderMode
    @Published var dailyLimitText: String
    @Published var batchSizeText: String
    @Published var retention: Double
    @Published var prefill: Bool
    @Published var hotkey: Int
    @Published var launchAtLogin: Bool
    @Published var isRecordingHotkey = false
    @Published var hotkeyHint = ""
    private var keyMonitor: Any?

    init() {
        let s = AppState.shared.settings
        mode = s.reminderMode
        dailyLimitText = String(s.dailyNewLimit)
        batchSizeText = String(s.batchSize)
        retention = s.retention
        prefill = s.clipboardPrefill
        hotkey = s.hotkeyPreset
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func reload() {
        stopRecordingHotkey()
        let s = AppState.shared.settings
        mode = s.reminderMode
        dailyLimitText = String(s.dailyNewLimit)
        batchSizeText = String(s.batchSize)
        retention = s.retention
        prefill = s.clipboardPrefill
        hotkey = s.hotkeyPreset
        launchAtLogin = SMAppService.mainApp.status == .enabled
        hotkeyHint = ""
    }

    var customHotkeyTitle: String {
        let s = AppState.shared.settings
        if s.hotkeyPreset == HotKeyManager.customPresetTag,
           s.hotkeyCarbonKeyCode > 0 {
            let label = HotKeyManager.displayString(
                carbonKeyCode: UInt32(s.hotkeyCarbonKeyCode),
                carbonModifiers: UInt32(s.hotkeyCarbonModifiers)
            )
            return "自定义（\(label)）"
        }
        return "自定义…"
    }

    func commitDailyLimit() {
        let n = Int(dailyLimitText.filter(\.isNumber)) ?? AppState.shared.settings.dailyNewLimit
        let clamped = min(50, max(1, n))
        dailyLimitText = String(clamped)
        AppState.shared.settings.dailyNewLimit = clamped
    }

    func commitBatchSize() {
        let n = Int(batchSizeText.filter(\.isNumber)) ?? AppState.shared.settings.batchSize
        let clamped = min(20, max(1, n))
        batchSizeText = String(clamped)
        AppState.shared.settings.batchSize = clamped
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            return
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func onHotkeySelectionChanged(_ new: Int) {
        if new == HotKeyManager.customPresetTag {
            AppState.shared.settings.hotkeyPreset = HotKeyManager.customPresetTag
            startRecordingHotkey()
            return
        }
        stopRecordingHotkey()
        AppState.shared.settings.hotkeyPreset = new
        HotKeyManager.shared.apply(preset: new)
        hotkeyHint = ""
    }

    func startRecordingHotkey() {
        stopRecordingHotkey()
        isRecordingHotkey = true
        hotkeyHint = "按下组合键（需含 ⌃/⌥/⇧/⌘）…"
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleRecordingKey(event)
        }
    }

    func stopRecordingHotkey() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        isRecordingHotkey = false
    }

    private func handleRecordingKey(_ event: NSEvent) -> NSEvent? {
        if event.keyCode == 53 { // Esc 取消录制
            stopRecordingHotkey()
            hotkey = AppState.shared.settings.hotkeyPreset
            hotkeyHint = "已取消"
            return nil
        }
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !mods.isEmpty else {
            hotkeyHint = "请加上修饰键后再试"
            return nil
        }
        let code = UInt32(event.keyCode)
        guard Key(carbonKeyCode: code) != nil else {
            hotkeyHint = "无法识别该主键"
            return nil
        }
        let carbonMods = mods.carbonFlags
        AppState.shared.settings.hotkeyPreset = HotKeyManager.customPresetTag
        AppState.shared.settings.hotkeyCarbonKeyCode = Int(code)
        AppState.shared.settings.hotkeyCarbonModifiers = Int(carbonMods)
        hotkey = HotKeyManager.customPresetTag
        HotKeyManager.shared.applyCustom(carbonKeyCode: code, carbonModifiers: carbonMods)
        let label = HotKeyManager.displayString(carbonKeyCode: code, carbonModifiers: carbonMods)
        hotkeyHint = "已设为 \(label)"
        stopRecordingHotkey()
        objectWillChange.send()
        return nil
    }
}

struct CombinedSettingsTab: View {
    @ObservedObject var general: GeneralSettingsViewModel
    @ObservedObject var llm: LLMSettingsViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                generalSection
                Divider()
                llmSection
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("通用").font(.headline)

            LabeledContent("提醒") {
                Picker("", selection: $general.mode) {
                    ForEach(ReminderMode.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: 220, alignment: .trailing)
            }
            .onChange(of: general.mode) { _, new in
                AppState.shared.settings.reminderMode = new
                CompanionPanelController.shared.updateVisibility()
            }
            if general.mode == .menuBarOnly {
                Text("此模式会隐藏桌面伙伴；其它模式下落在全屏之上置顶显示")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            LabeledContent("快捷键") {
                Picker("", selection: $general.hotkey) {
                    ForEach(Array(HotKeyManager.presets.enumerated()), id: \.offset) { i, p in
                        Text(p.label).tag(i)
                    }
                    Text(general.customHotkeyTitle).tag(HotKeyManager.customPresetTag)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: 220, alignment: .trailing)
            }
            .onChange(of: general.hotkey) { _, new in
                general.onHotkeySelectionChanged(new)
            }
            if general.isRecordingHotkey || !general.hotkeyHint.isEmpty {
                HStack {
                    Text(general.isRecordingHotkey ? "按下组合键…" : general.hotkeyHint)
                        .font(.caption)
                        .foregroundStyle(general.isRecordingHotkey ? Color.accentColor : .secondary)
                    if general.isRecordingHotkey {
                        Button("取消") {
                            general.stopRecordingHotkey()
                            general.hotkey = AppState.shared.settings.hotkeyPreset
                            general.hotkeyHint = ""
                        }
                        .font(.caption)
                    }
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 16) {
                HStack(spacing: 8) {
                    Text("每日上限")
                    TextField("", text: $general.dailyLimitText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 56)
                        .onSubmit { general.commitDailyLimit() }
                }
                HStack(spacing: 8) {
                    Text("每次复习")
                    TextField("", text: $general.batchSizeText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 56)
                        .onSubmit { general.commitBatchSize() }
                }
                Spacer(minLength: 0)
            }
            .onChange(of: general.dailyLimitText) { _, new in
                if new.count > 3 { general.dailyLimitText = String(new.prefix(3)) }
                if let n = Int(new), (1...50).contains(n) {
                    AppState.shared.settings.dailyNewLimit = n
                }
            }
            .onChange(of: general.batchSizeText) { _, new in
                if new.count > 3 { general.batchSizeText = String(new.prefix(3)) }
                if let n = Int(new), (1...20).contains(n) {
                    AppState.shared.settings.batchSize = n
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("保持率 \(Int(general.retention * 100))%")
                Slider(value: $general.retention, in: 0.7...0.97, step: 0.01)
                    .onChange(of: general.retention) { _, new in AppState.shared.settings.retention = new }
            }

            Toggle("唤起时预填剪贴板英文", isOn: $general.prefill)
                .onChange(of: general.prefill) { _, new in AppState.shared.settings.clipboardPrefill = new }
            Toggle("开机启动", isOn: $general.launchAtLogin)
                .onChange(of: general.launchAtLogin) { _, new in general.setLaunchAtLogin(new) }
        }
    }

    private var llmSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("LLM").font(.headline)

            VStack(alignment: .leading, spacing: 4) {
                Text("Base URL")
                TextField("", text: $llm.baseURL)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 480)
                    .onChange(of: llm.baseURL) { _, new in AppState.shared.settings.llmBaseURL = new }
                Text("如 https://api.deepseek.com/v1")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("模型")
                TextField("", text: $llm.model)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 480)
                    .onChange(of: llm.model) { _, new in AppState.shared.settings.llmModel = new }
                Text("如 deepseek-chat")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("API Key")
                SecureField("", text: $llm.apiKey)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 480)
                    .onChange(of: llm.apiKey) { _, new in AppState.shared.settings.llmAPIKey = new }
                Text("存于 Keychain，仅用于你主动提交的词或句")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("测试连接") { llm.testConnection() }
                Text(llm.testResult).font(.caption)
            }
            Text("兼容 OpenAI 接口：DeepSeek / 通义 / OpenAI 等均可。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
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

// MARK: - 宠物

@MainActor
final class PetSettingsViewModel: ObservableObject {
    @Published var importError = ""
    @Published var selectedPetId: String?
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
        CompanionPanelController.shared.updateVisibility()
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
            CompanionPanelController.shared.updateVisibility()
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
