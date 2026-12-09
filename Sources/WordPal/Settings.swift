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

    /// API Key：优先 Keychain；读失败绝不弹授权窗，回退 UserDefaults 镜像。
    /// 原因：ad-hoc 每次 `codesign -` 签名变化，钥匙串会把新包当成「别的 App」反复要密码。
    private static let apiKeyMirrorKey = "llmAPIKeyMirror"
    private static let apiKeyService = "dev.zfy.wordpal.llm"
    private static let apiKeyAccount = "apiKey"

    var llmAPIKey: String {
        get {
            if let key = Self.readKeychainSilently(), !key.isEmpty {
                if d.string(forKey: Self.apiKeyMirrorKey) != key {
                    d.set(key, forKey: Self.apiKeyMirrorKey)
                }
                return key
            }
            return d.string(forKey: Self.apiKeyMirrorKey) ?? ""
        }
        set {
            d.set(newValue, forKey: Self.apiKeyMirrorKey)
            Self.writeKeychainBestEffort(newValue)
        }
    }

    /// 静默读：禁止弹出「始终允许」系统对话框（设置页 / 60s tick 都会读 key）。
    private static func readKeychainSilently() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: apiKeyService,
            kSecAttrAccount as String: apiKeyAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func writeKeychainBestEffort(_ newValue: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: apiKeyService,
            kSecAttrAccount as String: apiKeyAccount,
        ]
        if newValue.isEmpty {
            // 删旧项也可能要授权；失败只打日志，镜像已清
            let status = SecItemDelete(query as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound {
                NSLog("WordPal: Keychain 删除 API key 失败 (OSStatus %d)，已改用本地镜像", status)
            }
            return
        }
        let data = Data(newValue.utf8)
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let update = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if update == errSecSuccess { return }
        if update == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            if addStatus != errSecSuccess && addStatus != errSecDuplicateItem {
                NSLog("WordPal: Keychain 写入失败 (OSStatus %d)，已保存到本地镜像", addStatus)
            }
            return
        }
        // 常见于重签后 ACL 不匹配：不弹窗、不强删，本地镜像已足够
        NSLog("WordPal: Keychain 更新失败 (OSStatus %d)，已保存到本地镜像", update)
    }

    var llmConfig: LLMConfig {
        LLMConfig(baseURL: llmBaseURL, apiKey: llmAPIKey, model: llmModel)
    }
}
