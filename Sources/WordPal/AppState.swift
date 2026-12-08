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
    @Published var pets: [PetPack] = []
    @Published var reminderPaused = false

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
        refresh()
    }

    func refresh() {
        dueCount = (try? store.dueWords(now: Date(), limit: 999).count) ?? 0
        words = (try? store.allWords()) ?? []
        pets = petLibrary.scan()
    }
}
