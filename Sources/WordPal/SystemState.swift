import AppKit
import CoreGraphics

enum SystemState {
    /// 指定屏幕上是否有其他 App 的全屏窗口（origin+尺寸均匹配该屏 ±2pt）
    static func isFullscreen(on screen: NSScreen) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let screens = NSScreen.screens.map { $0.frame }
        let primaryHeight = screens.first { $0.origin == .zero }?.height ?? screens.first?.height ?? 0
        let target = screen.frame
        let targetCG = CGRect(
            x: target.origin.x,
            y: primaryHeight - target.maxY,
            width: target.width,
            height: target.height
        )
        let ownPID = Int32(ProcessInfo.processInfo.processIdentifier)
        for w in list {
            guard let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != ownPID,
                  let boundsDict = w[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            if abs(targetCG.origin.x - bounds.origin.x) < 2
                && abs(targetCG.origin.y - bounds.origin.y) < 2
                && abs(targetCG.width - bounds.width) < 2
                && abs(targetCG.height - bounds.height) < 2 {
                return true
            }
        }
        return false
    }

    /// 任一屏幕全屏（兼容旧调用）
    static var isFullscreen: Bool {
        NSScreen.screens.contains { isFullscreen(on: $0) }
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

    /// 抑制提醒/伙伴：专注中，或指定屏（默认主屏）处于全屏。
    /// 副屏全屏不应拖死主屏上的伙伴。
    static func isSuppressed(on screen: NSScreen? = NSScreen.main) -> Bool {
        if isFocusOn { return true }
        guard let screen else { return isFullscreen }
        return isFullscreen(on: screen)
    }
}
