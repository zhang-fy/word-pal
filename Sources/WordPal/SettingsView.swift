import AppKit
import HotKey
import ServiceManagement
import SwiftUI
import WordKit

@MainActor
final class SettingsController: NSObject, NSWindowDelegate {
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
            w.delegate = self
            WordPalTheme.applyLightAppearance(to: w)
            w.contentView = NSHostingView(rootView: SettingsView(general: general, llm: llm, pet: pet))
            w.center()
            window = w
        }
        // 先出窗，避免宠物全量 decode 挡住首帧
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        general.reload()
        llm.reload()
        pet.reload()
        CompanionPanelController.shared.ensureOnScreen()
        CompanionPanelController.shared.updateVisibility()
    }

    func windowWillClose(_ notification: Notification) {
        pet.releasePreviewMemory()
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
        .wordPalPanelChrome()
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
    @Published var speechVoiceId: String
    @Published var speechRate: Double
    @Published var englishVoices: [SpeechService.VoiceOption] = []
    @Published var waterReminderEnabled: Bool
    @Published var waterMinutesText: String
    @Published var standReminderEnabled: Bool
    @Published var standMinutesText: String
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
        speechRate = Double(s.speechRate)
        // 音色列表偏慢，延后到首次 reload / 打开设置再填，避免拖慢控制器初始化
        speechVoiceId = s.speechVoiceIdentifier
        englishVoices = []
        waterReminderEnabled = s.waterReminderEnabled
        waterMinutesText = String(s.waterReminderMinutes)
        standReminderEnabled = s.standReminderEnabled
        standMinutesText = String(s.standReminderMinutes)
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
        speechRate = Double(s.speechRate)
        waterReminderEnabled = s.waterReminderEnabled
        waterMinutesText = String(s.waterReminderMinutes)
        standReminderEnabled = s.standReminderEnabled
        standMinutesText = String(s.standReminderMinutes)
        if englishVoices.isEmpty {
            englishVoices = SpeechService.shared.availableEnglishVoices()
        }
        speechVoiceId = Self.normalizedVoiceId(s.speechVoiceIdentifier, voices: englishVoices)
        // 已卸载的音色写回自动选择，避免设置页显示幽灵项
        if speechVoiceId != s.speechVoiceIdentifier {
            AppState.shared.settings.speechVoiceIdentifier = speechVoiceId
        }
    }

    func commitWaterMinutes() {
        let n = Int(waterMinutesText.filter(\.isNumber)) ?? AppState.shared.settings.waterReminderMinutes
        let clamped = min(120, max(15, n))
        waterMinutesText = String(clamped)
        AppState.shared.settings.waterReminderMinutes = clamped
        WellnessScheduler.shared.reschedule()
    }

    func commitStandMinutes() {
        let n = Int(standMinutesText.filter(\.isNumber)) ?? AppState.shared.settings.standReminderMinutes
        let clamped = min(180, max(30, n))
        standMinutesText = String(clamped)
        AppState.shared.settings.standReminderMinutes = clamped
        WellnessScheduler.shared.reschedule()
    }

    /// 空 = 自动；若 identifier 不在本机列表则清空。
    private static func normalizedVoiceId(_ stored: String, voices: [SpeechService.VoiceOption]) -> String {
        if stored.isEmpty { return "" }
        return voices.contains(where: { $0.id == stored }) ? stored : ""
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
            VStack(alignment: .leading, spacing: 18) {
                generalSection
                llmSection
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(WordPalTheme.paper)
    }

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            WordPalSectionHeader(title: "通用")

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
                    .foregroundStyle(WordPalTheme.inkMuted)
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
                        .foregroundStyle(general.isRecordingHotkey ? WordPalTheme.forest : WordPalTheme.inkMuted)
                    if general.isRecordingHotkey {
                        Button("取消") {
                            general.stopRecordingHotkey()
                            general.hotkey = AppState.shared.settings.hotkeyPreset
                            general.hotkeyHint = ""
                        }
                        .buttonStyle(WordPalQuietButtonStyle())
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
                    .foregroundStyle(WordPalTheme.ink)
                Text("越高复习越勤、记得更牢；越低复习越少、省时间但更容易忘。一般用 90% 即可。")
                    .font(.caption)
                    .foregroundStyle(WordPalTheme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Slider(value: $general.retention, in: 0.7...0.97, step: 0.01)
                    .tint(WordPalTheme.forest)
                    .onChange(of: general.retention) { _, new in AppState.shared.settings.retention = new }
            }

            Toggle("唤起时预填剪贴板英文", isOn: $general.prefill)
                .toggleStyle(.switch)
                .tint(WordPalTheme.forest)
                .onChange(of: general.prefill) { _, new in AppState.shared.settings.clipboardPrefill = new }
            Toggle("开机启动", isOn: $general.launchAtLogin)
                .toggleStyle(.switch)
                .tint(WordPalTheme.forest)
                .onChange(of: general.launchAtLogin) { _, new in general.setLaunchAtLogin(new) }

            Divider().overlay(WordPalTheme.paperLine.opacity(0.8))

            Text("健康提醒")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WordPalTheme.ink)

            HStack(alignment: .top, spacing: 12) {
                wellnessColumn(
                    title: "喝水",
                    enabled: $general.waterReminderEnabled,
                    minutesText: $general.waterMinutesText,
                    onToggle: { on in
                        AppState.shared.settings.waterReminderEnabled = on
                        WellnessScheduler.shared.reschedule()
                    },
                    onSubmitMinutes: { general.commitWaterMinutes() },
                    minuteRange: 15...120,
                    onValidMinutes: { n in
                        AppState.shared.settings.waterReminderMinutes = n
                        WellnessScheduler.shared.reschedule()
                    }
                )
                wellnessColumn(
                    title: "站立",
                    enabled: $general.standReminderEnabled,
                    minutesText: $general.standMinutesText,
                    onToggle: { on in
                        AppState.shared.settings.standReminderEnabled = on
                        WellnessScheduler.shared.reschedule()
                    },
                    onSubmitMinutes: { general.commitStandMinutes() },
                    minuteRange: 30...180,
                    onValidMinutes: { n in
                        AppState.shared.settings.standReminderMinutes = n
                        WellnessScheduler.shared.reschedule()
                    }
                )
            }
            Text("伙伴气泡提醒；暂停提醒或隐藏伙伴时不弹。")
                .font(.caption)
                .foregroundStyle(WordPalTheme.inkMuted)

            Divider().overlay(WordPalTheme.paperLine.opacity(0.8))

            LabeledContent("朗读音色") {
                Picker("", selection: $general.speechVoiceId) {
                    Text("自动（优先 Karen en-AU）").tag("")
                    ForEach(general.englishVoices) { voice in
                        Text(voice.label).tag(voice.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: 260, alignment: .trailing)
            }
            .onChange(of: general.speechVoiceId) { _, new in
                AppState.shared.settings.speechVoiceIdentifier = new
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("朗读语速")
                    .foregroundStyle(WordPalTheme.ink)
                Slider(value: $general.speechRate, in: 0.40...0.60, step: 0.01)
                    .tint(WordPalTheme.forest)
                    .onChange(of: general.speechRate) { _, new in
                        AppState.shared.settings.speechRate = Float(new)
                    }
            }

            HStack(spacing: 10) {
                Button("试听") { SpeechService.shared.preview() }
                    .buttonStyle(WordPalSecondaryButtonStyle())
                    .disabled(general.englishVoices.isEmpty)
                if general.englishVoices.isEmpty {
                    Text("未找到英文音色，请到系统设置 → 辅助功能 → 朗读内容 下载")
                        .font(.caption)
                        .foregroundStyle(WordPalTheme.amber)
                } else {
                    Text("更高质量音色可在「系统设置 → 辅助功能 → 朗读内容」下载")
                        .font(.caption)
                        .foregroundStyle(WordPalTheme.inkMuted)
                }
            }
        }
        .wordPalCard()
    }

    private func wellnessColumn(
        title: String,
        enabled: Binding<Bool>,
        minutesText: Binding<String>,
        onToggle: @escaping (Bool) -> Void,
        onSubmitMinutes: @escaping () -> Void,
        minuteRange: ClosedRange<Int>,
        onValidMinutes: @escaping (Int) -> Void
    ) -> some View {
        let enabledBinding = Binding<Bool>(
            get: { enabled.wrappedValue },
            set: { enabled.wrappedValue = $0; onToggle($0) }
        )
        let minutesBinding = Binding<String>(
            get: { minutesText.wrappedValue },
            set: { new in
                let next = new.count > 3 ? String(new.prefix(3)) : new
                minutesText.wrappedValue = next
                if let n = Int(next), minuteRange.contains(n) {
                    onValidMinutes(n)
                }
            }
        )
        return VStack(alignment: .leading, spacing: 8) {
            Toggle(title, isOn: enabledBinding)
                .toggleStyle(.switch)
                .tint(WordPalTheme.forest)
            HStack(spacing: 6) {
                Text("间隔")
                    .font(.caption)
                    .foregroundStyle(WordPalTheme.inkMuted)
                TextField("", text: minutesBinding)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 48)
                    .disabled(!enabled.wrappedValue)
                    .onSubmit(onSubmitMinutes)
                Text("分钟")
                    .font(.caption)
                    .foregroundStyle(WordPalTheme.inkMuted)
                Spacer(minLength: 0)
            }
            .opacity(enabled.wrappedValue ? 1 : 0.45)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(WordPalTheme.paperRaised)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(WordPalTheme.paperLine.opacity(0.7), lineWidth: 1)
                )
        )
    }

    private var llmSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            WordPalSectionHeader(title: "LLM")

            VStack(alignment: .leading, spacing: 4) {
                Text("Base URL")
                    .foregroundStyle(WordPalTheme.ink)
                TextField("", text: $llm.baseURL)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 480)
                    .onChange(of: llm.baseURL) { _, new in AppState.shared.settings.llmBaseURL = new }
                Text("如 https://api.deepseek.com/v1")
                    .font(.caption)
                    .foregroundStyle(WordPalTheme.inkMuted)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("模型")
                    .foregroundStyle(WordPalTheme.ink)
                TextField("", text: $llm.model)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 480)
                    .onChange(of: llm.model) { _, new in AppState.shared.settings.llmModel = new }
                Text("如 deepseek-chat")
                    .font(.caption)
                    .foregroundStyle(WordPalTheme.inkMuted)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("API Key")
                    .foregroundStyle(WordPalTheme.ink)
                SecureField("", text: $llm.apiKey)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 480)
                    .onChange(of: llm.apiKey) { _, new in AppState.shared.settings.llmAPIKey = new }
                Text("保存在本机；仅用于你主动提交的词或句")
                    .font(.caption)
                    .foregroundStyle(WordPalTheme.inkMuted)
            }

            HStack(spacing: 10) {
                Button("测试连接") { llm.testConnection() }
                    .buttonStyle(WordPalSecondaryButtonStyle())
                Text(llm.testResult)
                    .font(.caption)
                    .foregroundStyle(WordPalTheme.inkMuted)
            }
            Text("兼容 OpenAI 接口：DeepSeek / 通义 / OpenAI 等均可。")
                .font(.caption)
                .foregroundStyle(WordPalTheme.inkMuted)
        }
        .wordPalCard()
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
    /// 每包只留一张缩小缩略图，避免把整页 idle 动画帧堆在设置里。
    @Published var previewThumbnails: [String: CGImage] = [:]
    @Published var previewsLoading = false
    private var previewLoadTask: Task<Void, Never>?

    init() {
        selectedPetId = AppState.shared.settings.selectedPetId
    }

    /// 打开设置时只同步选中项，不重扫宠物、不抽帧。
    func reload() {
        importError = ""
        selectedPetId = AppState.shared.settings.selectedPetId
    }

    /// 进入宠物页时再懒加载预览；已有缓存且 id 集合一致则跳过。
    func ensurePreviewsLoaded() {
        let packs = AppState.shared.pets
        let ids = Set(packs.map(\.id))
        if !ids.isEmpty, Set(previewThumbnails.keys) == ids { return }
        previewLoadTask?.cancel()
        previewsLoading = true
        previewLoadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var map = self.previewThumbnails
            for pack in packs {
                if Task.isCancelled { return }
                if map[pack.id] != nil { continue }
                map[pack.id] = try? AppState.shared.petLibrary.previewThumbnail(pack: pack)
                self.previewThumbnails = map
                await Task.yield()
            }
            map = map.filter { ids.contains($0.key) }
            self.previewThumbnails = map
            self.previewsLoading = false
        }
    }

    func reloadPreviews(forcePetsRefresh: Bool = false) {
        if forcePetsRefresh {
            AppState.shared.refreshPets(force: true)
            AppState.shared.ensureDefaultPetSelection()
        }
        previewThumbnails = [:]
        ensurePreviewsLoaded()
    }

    /// 关掉设置时可调用，尽快释放预览图。
    func releasePreviewMemory() {
        previewLoadTask?.cancel()
        previewThumbnails = [:]
        previewsLoading = false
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
            reloadPreviews(forcePetsRefresh: true)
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
        VStack(alignment: .leading, spacing: 12) {
            WordPalSectionHeader(title: "宠物")

            if viewModel.previewsLoading && viewModel.previewThumbnails.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("加载宠物预览…")
                        .font(.caption)
                        .foregroundStyle(WordPalTheme.inkMuted)
                }
            }

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(state.pets) { pack in
                        let selected = viewModel.selectedPetId == pack.id
                        HStack(spacing: 12) {
                            if let thumb = viewModel.previewThumbnails[pack.id] {
                                Image(nsImage: NSImage(cgImage: thumb, size: NSSize(width: 48, height: 52)))
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: 48, height: 52)
                            } else {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(WordPalTheme.paperLine.opacity(0.45))
                                    .frame(width: 48, height: 52)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pack.displayName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(WordPalTheme.ink)
                                Text(pack.description)
                                    .font(.caption)
                                    .foregroundStyle(WordPalTheme.inkMuted)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(WordPalTheme.forest)
                            } else {
                                Button("选用") { viewModel.selectPet(pack.id) }
                                    .buttonStyle(WordPalSecondaryButtonStyle())
                            }
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(selected ? WordPalTheme.forestSoft : WordPalTheme.paperRaised)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(
                                            selected ? WordPalTheme.forest.opacity(0.4) : WordPalTheme.paperLine.opacity(0.7),
                                            lineWidth: 1
                                        )
                                )
                        )
                    }
                }
            }

            if !viewModel.importError.isEmpty {
                Text(viewModel.importError)
                    .font(.caption)
                    .foregroundStyle(WordPalTheme.danger)
            }
            HStack(spacing: 10) {
                Button("导入宠物包…") { viewModel.importPack() }
                    .buttonStyle(WordPalPrimaryButtonStyle())
                Button("打开宠物目录") { NSWorkspace.shared.open(state.petLibrary.directory) }
                    .buttonStyle(WordPalSecondaryButtonStyle())
            }
            Text("可选用安装包内置预设；也可导入 petdex.dev 宠物包（文件夹或 zip），v1/v2 自动识别。本机已有同名包不会被预设覆盖。")
                .font(.caption)
                .foregroundStyle(WordPalTheme.inkMuted)
        }
        .padding(20)
        .background(WordPalTheme.paper)
        .onAppear { viewModel.ensurePreviewsLoaded() }
        .dropDestination(for: URL.self) { urls, _ in
            for url in urls { viewModel.importURL(url) }
            return true
        }
    }
}
