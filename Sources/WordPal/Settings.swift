import Foundation
import Security
import WordKit

enum ReminderMode: Int, CaseIterable, Identifiable {
    case companionAndAuto = 0, companionOnly = 1, menuBarOnly = 2
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .companionAndAuto: "伙伴 + 非全屏自动弹窗"
        case .companionOnly: "仅伙伴提醒"
        case .menuBarOnly: "仅菜单栏通知"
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
            SecItemDelete(query as CFDictionary)
            guard !newValue.isEmpty else { return }
            var add = query
            add[kSecValueData as String] = Data(newValue.utf8)
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    var llmConfig: LLMConfig {
        LLMConfig(baseURL: llmBaseURL, apiKey: llmAPIKey, model: llmModel)
    }
}
