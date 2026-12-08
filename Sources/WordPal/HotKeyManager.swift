import Foundation
import HotKey

@MainActor
final class HotKeyManager {
    static let shared = HotKeyManager()
    private var hotKey: HotKey?

    func start() {
        let hk = HotKey(key: .w, modifiers: [.control, .option])
        hk.keyDownHandler = {
            CapturePanelController.shared.show()
        }
        hotKey = hk
    }
}
