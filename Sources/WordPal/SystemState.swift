import AppKit
import CoreGraphics

enum SystemState {
    /// 当前 Space 是否有其他 App 的全屏窗口（窗口 layer 0 且 origin+尺寸均匹配某块屏幕）
    static var isFullscreen: Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let screens = NSScreen.screens.map { $0.frame }
        // CGWindowList bounds 为左上原点（CG 坐标），NSScreen.frame 为左下原点（AppKit 坐标），
        // 先统一换算到 CG 坐标再比对，避免跨坐标系误判
        let primaryHeight = screens.first { $0.origin == .zero }?.height ?? screens.first?.height ?? 0
        let screenCGFrames = screens.map {
            CGRect(x: $0.origin.x, y: primaryHeight - $0.maxY, width: $0.width, height: $0.height)
        }
        let ownPID = Int32(ProcessInfo.processInfo.processIdentifier)
        for w in list {
            guard let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != ownPID,
                  let boundsDict = w[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            // origin+尺寸双重匹配（±2pt）：最大化窗口 origin 通常含菜单栏偏移，不算全屏
            if screenCGFrames.contains(where: {
                abs($0.origin.x - bounds.origin.x) < 2 && abs($0.origin.y - bounds.origin.y) < 2
                    && abs($0.width - bounds.width) < 2 && abs($0.height - bounds.height) < 2
            }) {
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
