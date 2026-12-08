import AppKit
import CoreGraphics

enum SystemState {
    /// 当前 Space 是否有其他 App 的全屏窗口（窗口 layer 0 且尺寸等于某块屏幕）
    static var isFullscreen: Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let screens = NSScreen.screens.map { $0.frame }
        let ownPID = Int32(ProcessInfo.processInfo.processIdentifier)
        for w in list {
            guard let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != ownPID,
                  let boundsDict = w[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            if screens.contains(where: { abs($0.width - bounds.width) < 2 && abs($0.height - bounds.height) < 2 }) {
                return true
            }
        }
        return false
    }

    /// 专注模式（读取系统 DND 断言文件，只读，尽力而为）
    static var isFocusOn: Bool {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let records = obj["storeAssertionRecords"] as? [Any] else { return false }
        return !records.isEmpty
    }

    static var isSuppressed: Bool { isFullscreen || isFocusOn }
}
