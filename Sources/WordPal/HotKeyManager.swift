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

    /// 自定义快捷键在 Picker 中的 tag。
    static let customPresetTag = -1

    func start() {
        applyFromSettings()
    }

    func applyFromSettings() {
        let s = AppState.shared.settings
        if s.hotkeyPreset == Self.customPresetTag {
            applyCustom(
                carbonKeyCode: UInt32(s.hotkeyCarbonKeyCode),
                carbonModifiers: UInt32(s.hotkeyCarbonModifiers)
            )
        } else {
            apply(preset: s.hotkeyPreset)
        }
    }

    func apply(preset: Int) {
        let p = Self.presets[max(0, preset) % Self.presets.count]
        let hk = HotKey(key: p.key, modifiers: p.modifiers)
        hk.keyDownHandler = { CapturePanelController.shared.show() }
        hotKey = hk
    }

    func applyCustom(carbonKeyCode: UInt32, carbonModifiers: UInt32) {
        guard carbonKeyCode > 0, carbonModifiers > 0 else {
            apply(preset: 0)
            return
        }
        let hk = HotKey(carbonKeyCode: carbonKeyCode, carbonModifiers: carbonModifiers)
        hk.keyDownHandler = { CapturePanelController.shared.show() }
        hotKey = hk
    }

    static func displayString(carbonKeyCode: UInt32, carbonModifiers: UInt32) -> String {
        let mods = NSEvent.ModifierFlags(carbonFlags: carbonModifiers)
        let keyPart = Key(carbonKeyCode: carbonKeyCode)?.description.uppercased() ?? "?"
        return mods.description + keyPart
    }

    static func currentDisplayLabel(settings: AppSettings = AppState.shared.settings) -> String {
        if settings.hotkeyPreset == customPresetTag {
            return displayString(
                carbonKeyCode: UInt32(settings.hotkeyCarbonKeyCode),
                carbonModifiers: UInt32(settings.hotkeyCarbonModifiers)
            )
        }
        let i = max(0, settings.hotkeyPreset) % presets.count
        return presets[i].label
    }
}
