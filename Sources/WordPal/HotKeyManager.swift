import AppKit
import HotKey

@MainActor
final class HotKeyManager {
    static let shared = HotKeyManager()
    private var hotKey: HotKey?

    static let presets: [(key: Key, modifiers: NSEvent.ModifierFlags, label: String)] = [
        (.w, [.control, .option], "⌃⌥W"),
        (.w, [.command, .option], "⌥⌘W"),
        (.e, [.control, .option], "⌃⌥E"),
        (.v, [.command, .shift], "⇧⌘V"),
    ]

    func start() {
        apply(preset: AppState.shared.settings.hotkeyPreset)
    }

    func apply(preset: Int) {
        let p = Self.presets[preset % Self.presets.count]
        let hk = HotKey(key: p.key, modifiers: p.modifiers)
        hk.keyDownHandler = { CapturePanelController.shared.show() }
        hotKey = hk
    }
}
