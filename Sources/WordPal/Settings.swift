import Foundation
import Security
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

    // API key 存 Keychain
    var llmAPIKey: String {
        get {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "dev.zfy.wordpal.llm",
                kSecAttrAccount as String: "apiKey",
                kSecReturnData as String: true,
            ]
            var item: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
                  let data = item as? Data else { return "" }
            return String(data: data, encoding: .utf8) ?? ""
        }
        set {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "dev.zfy.wordpal.llm",
                kSecAttrAccount as String: "apiKey",
            ]
            // 空值：删除（不存在视为成功），失败不静默
            guard !newValue.isEmpty else {
                let status = SecItemDelete(query as CFDictionary)
                if status != errSecSuccess && status != errSecItemNotFound {
                    NSLog("WordPal: Keychain 删除 API key 失败 (OSStatus %d)", status)
                }
                return
            }
            // 非空值：upsert，先更新，不存在再新增，避免先删后加的丢 key 窗口
            let data = Data(newValue.utf8)
            let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            if status == errSecItemNotFound {
                var add = query
                add[kSecValueData as String] = data
                let addStatus = SecItemAdd(add as CFDictionary, nil)
                if addStatus != errSecSuccess {
                    NSLog("WordPal: Keychain 写入 API key 失败 (OSStatus %d)", addStatus)
                }
            } else if status != errSecSuccess {
                NSLog("WordPal: Keychain 更新 API key 失败 (OSStatus %d)", status)
            }
        }
    }

    var llmConfig: LLMConfig {
        LLMConfig(baseURL: llmBaseURL, apiKey: llmAPIKey, model: llmModel)
    }
}
