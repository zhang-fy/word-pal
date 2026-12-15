import SwiftUI
import AppKit
import WordKit

@main
struct WordPalApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @ObservedObject private var state = AppState.shared

    var body: some Scene {
        MenuBarExtra {
            Text("到期单词：\(state.dueCount) 个")
            Button("刷新") { state.refresh() }
            Button("存入生词") { CapturePanelController.shared.show() }
            Button("开始复习") { ReminderScheduler.shared.startReview(userInitiated: true) }
            Button(state.reminderPaused ? "恢复提醒" : "暂停提醒") {
                state.reminderPaused.toggle()
            }
            Divider()
            Button("词库") { WordListController.shared.show() }
            Button("设置") { SettingsController.shared.show() }
            Button("打开数据目录") {
                NSWorkspace.shared.open(AppState.supportDirectory)
            }
            Button("退出") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: state.dueCount > 0 ? "bell.badge" : "book")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        HotKeyManager.shared.start()
        CompanionPanelController.shared.start()
        ReminderScheduler.shared.start()
        WellnessScheduler.shared.start()
        // 自动化验收 / 调试：open …/WordPal.app --args --show-settings
        if CommandLine.arguments.contains("--show-settings") {
            DispatchQueue.main.async { SettingsController.shared.show() }
        }
    }
}
