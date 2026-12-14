import AppKit
import Foundation
import SwiftUI
import WordKit

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    let store: Store
    var settings = AppSettings()
    let petLibrary: PetLibrary
    @Published var dueCount = 0
    @Published var words: [Word] = []
    /// 词库展示用：wordId → 下次复习时间
    @Published var dueByWordId: [Int64: Date] = [:]
    @Published var pets: [PetPack] = []
    @Published var reminderPaused = false
    /// 宠物目录签名（子目录名+修改时间）；未变则跳过昂贵的 validate/scan。
    private var petsDirectorySignature: String?

    var scheduler: Scheduler { Scheduler(retention: settings.retention) }
    var llm: LLMClient { LLMClient(config: settings.llmConfig) }

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("WordPal", isDirectory: true)
    }

    private init() {
        let dir = Self.supportDirectory
        petLibrary = PetLibrary(directory: dir.appendingPathComponent("Pets", isDirectory: true))
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: petLibrary.directory, withIntermediateDirectories: true)
            store = try Store(path: dir.appendingPathComponent("wordpal.sqlite").path)
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "单词本数据库打开失败：\(error)"
            alert.runModal()
            NSApp.terminate(nil)
            fatalError("单词本数据库打开失败：\(error)") // terminate 不返回；此处仅为满足初始化完备性
        }
        PetBundleSeeder.seedMissingPacks(into: petLibrary.directory)
        refresh()
        ensureDefaultPetSelection()
    }

    /// 刷新词库与到期数；宠物目录仅在有变化或 `forcePets` 时重扫。
    func refresh(forcePets: Bool = false) {
        refreshLibrary()
        refreshPets(force: forcePets)
    }

    func refreshLibrary() {
        dueCount = (try? store.dueWords(now: Date(), limit: 999).count) ?? 0
        let entries = (try? store.allWordsWithDue()) ?? []
        words = entries.map(\.0)
        dueByWordId = Dictionary(uniqueKeysWithValues: entries.map { ($0.0.id, $0.1) })
    }

    func refreshPets(force: Bool = false) {
        let signature = currentPetsDirectorySignature()
        if !force, signature == petsDirectorySignature, !pets.isEmpty { return }
        petsDirectorySignature = signature
        pets = petLibrary.scan().sorted { $0.id < $1.id }
    }

    /// 未选过或所选包已失效时，自动选用按 id 排序的第一个。
    func ensureDefaultPetSelection() {
        let current = settings.selectedPetId
        if let current, pets.contains(where: { $0.id == current }) { return }
        settings.selectedPetId = pets.first?.id
    }

    private func currentPetsDirectorySignature() -> String {
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(
            at: petLibrary.directory,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls.compactMap { url -> String? in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
            guard values?.isDirectory == true else { return nil }
            let t = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
            return "\(url.lastPathComponent):\(Int(t))"
        }
        .sorted()
        .joined(separator: "|")
    }
}
