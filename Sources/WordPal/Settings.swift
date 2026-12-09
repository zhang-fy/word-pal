import Foundation
import WordKit

enum ReminderMode: Int, CaseIterable, Identifiable {
    case companionAndAuto = 0, companionOnly = 1, menuBarOnly = 2
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .companionAndAuto: "伙伴+自动弹"
        case .companionOnly: "仅伙伴"
        case .menuBarOnly: "仅菜单栏"
        }
    }
}

struct AppSettings {
    private let d = UserDefaults.standard

    var reminderMode: ReminderMode {
        get { ReminderMode(rawValue: d.integer(forKey: "reminderMode")) ?? .companionAndAuto }
        set { d.set(newValue.rawValue, forKey: "reminderMode") }
    }
    var dailyNewLimit: Int {
        get { d.object(forKey: "dailyNewLimit") == nil ? 15 : d.integer(forKey: "dailyNewLimit") }
        set { d.set(newValue, forKey: "dailyNewLimit") }
    }
    var batchSize: Int {
        get { d.object(forKey: "batchSize") == nil ? 5 : d.integer(forKey: "batchSize") }
        set { d.set(newValue, forKey: "batchSize") }
    }
    var retention: Double {
        get { d.object(forKey: "retention") == nil ? 0.9 : d.double(forKey: "retention") }
        set { d.set(newValue, forKey: "retention") }
    }
    var clipboardPrefill: Bool {
        get { d.object(forKey: "clipboardPrefill") == nil ? true : d.bool(forKey: "clipboardPrefill") }
        set { d.set(newValue, forKey: "clipboardPrefill") }
    }
    /// ≥0 为 HotKeyManager.presets 下标；`-1` 表示使用自定义 carbon 组合。
    var hotkeyPreset: Int {
        get { d.object(forKey: "hotkeyPreset") == nil ? 0 : d.integer(forKey: "hotkeyPreset") }
        set { d.set(newValue, forKey: "hotkeyPreset") }
    }
    var hotkeyCarbonKeyCode: Int {
        get { d.integer(forKey: "hotkeyCarbonKeyCode") }
        set { d.set(newValue, forKey: "hotkeyCarbonKeyCode") }
    }
    var hotkeyCarbonModifiers: Int {
        get { d.integer(forKey: "hotkeyCarbonModifiers") }
        set { d.set(newValue, forKey: "hotkeyCarbonModifiers") }
    }
    var llmBaseURL: String {
        get { d.string(forKey: "llmBaseURL") ?? "" }
        set { d.set(newValue, forKey: "llmBaseURL") }
    }
    var llmModel: String {
        get { d.string(forKey: "llmModel") ?? "" }
        set { d.set(newValue, forKey: "llmModel") }
    }
    var selectedPetId: String? {
        get { d.string(forKey: "selectedPetId") }
        set { d.set(newValue, forKey: "selectedPetId") }
    }
    var companionX: Double {
        get { d.object(forKey: "companionX") == nil ? 40 : d.double(forKey: "companionX") }
        set { d.set(newValue, forKey: "companionX") }
    }
    var companionY: Double {
        get { d.object(forKey: "companionY") == nil ? 300 : d.double(forKey: "companionY") }
        set { d.set(newValue, forKey: "companionY") }
    }

    /// API Key 只存 UserDefaults。
    /// ad-hoc / 频繁重打包时写钥匙串会因签名变化反复弹「输入密码」；开发期不再触碰 Keychain。
    /// 正式分发若有稳定 Developer ID，可再改回钥匙串。
    private static let apiKeyStorageKey = "llmAPIKeyMirror"

    var llmAPIKey: String {
        get { d.string(forKey: Self.apiKeyStorageKey) ?? "" }
        set { d.set(newValue, forKey: Self.apiKeyStorageKey) }
    }

    var llmConfig: LLMConfig {
        LLMConfig(baseURL: llmBaseURL, apiKey: llmAPIKey, model: llmModel)
    }
}
