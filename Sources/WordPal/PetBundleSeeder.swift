import Foundation

/// 将 App 包内 `Resources/Pets/` 缺省拷贝到 Application Support（已存在不覆盖）。
enum PetBundleSeeder {
    static func seedMissingPacks(into destination: URL) {
        let fm = FileManager.default
        guard let bundledRoot = Bundle.main.resourceURL?.appendingPathComponent("Pets", isDirectory: true),
              fm.fileExists(atPath: bundledRoot.path) else { return }

        let children = (try? fm.contentsOfDirectory(
            at: bundledRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        for child in children {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: child.path, isDirectory: &isDir), isDir.boolValue else { continue }
            // 跳过无 pet.json 的说明目录
            let manifest = child.appendingPathComponent("pet.json")
            guard fm.fileExists(atPath: manifest.path) else { continue }

            let dest = destination.appendingPathComponent(child.lastPathComponent, isDirectory: true)
            if fm.fileExists(atPath: dest.path) { continue }
            do {
                try fm.copyItem(at: child, to: dest)
            } catch {
                // 单个包失败不阻断启动
                NSLog("WordPal: 预设宠物拷贝失败 \(child.lastPathComponent): \(error)")
            }
        }
    }
}
