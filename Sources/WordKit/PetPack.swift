import Foundation
import CoreGraphics
import ImageIO

public enum PetLayout: String, Sendable {
    case v1, v2
}

public enum PetState: Int, CaseIterable, Sendable {
    case idle = 0, runningRight, runningLeft, waving, jumping, failed, waiting, running, review

    /// 每行帧数（v1/v2 的 0-8 行一致）
    public var frameCount: Int {
        switch self {
        case .idle: 6
        case .runningRight, .runningLeft, .failed: 8
        case .waving: 4
        case .jumping: 5
        case .waiting, .running, .review: 6
        }
    }
}

public struct PetPack: Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let description: String
    public let directory: URL
    public let sheetURL: URL
    public let layout: PetLayout
}

public enum PetPackError: Error, Equatable {
    case missingManifest, badManifest, missingSheet, badImageSize(Int, Int), noAlpha, emptyIdleRow
}

public struct PetLibrary: Sendable {
    public let directory: URL
    public static let cellWidth = 192
    public static let cellHeight = 208

    /// 桌面伙伴显示约 72×78pt；按 2x 抽帧即可，避免整表 RGBA 常驻内存。
    public static let companionFrameWidth = 144
    public static let companionFrameHeight = 156
    /// 设置页预览约 48×52pt。
    public static let previewFrameWidth = 96
    public static let previewFrameHeight = 104

    public init(directory: URL) {
        self.directory = directory
    }

    public func scan() -> [PetPack] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return dirs.compactMap { try? validate(directory: $0) }
    }

    public func validate(directory packDir: URL) throws -> PetPack {
        let manifestURL = packDir.appendingPathComponent("pet.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else { throw PetPackError.missingManifest }
        struct Manifest: Decodable {
            let id: String, displayName: String, description: String?, spritesheetPath: String
        }
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestURL)) else {
            throw PetPackError.badManifest
        }
        let sheetURL = packDir.appendingPathComponent(manifest.spritesheetPath)
        guard FileManager.default.fileExists(atPath: sheetURL.path) else { throw PetPackError.missingSheet }

        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldCacheImmediately: false,
        ]
        guard let source = CGImageSourceCreateWithURL(sheetURL as CFURL, sourceOptions as CFDictionary) else {
            throw PetPackError.missingSheet
        }

        // 优先读属性拿尺寸，减少不必要缓存
        var width = 0
        var height = 0
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            width = (props[kCGImagePropertyPixelWidth] as? Int)
                ?? (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
            height = (props[kCGImagePropertyPixelHeight] as? Int)
                ?? (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        }

        guard let image = CGImageSourceCreateImageAtIndex(source, 0, sourceOptions as CFDictionary) else {
            throw PetPackError.missingSheet
        }
        if width == 0 || height == 0 {
            width = image.width
            height = image.height
        }

        let layout: PetLayout
        switch (width, height) {
        case (1536, 1872): layout = .v1
        case (1536, 2288): layout = .v2
        default: throw PetPackError.badImageSize(width, height)
        }
        guard image.alphaInfo != .none && image.alphaInfo != .noneSkipLast && image.alphaInfo != .noneSkipFirst else {
            throw PetPackError.noAlpha
        }
        // idle 行（第 0 行）6 格必须非全透明
        for col in 0..<PetState.idle.frameCount where Self.isCellEmpty(image, row: 0, col: col) {
            throw PetPackError.emptyIdleRow
        }
        return PetPack(id: manifest.id, displayName: manifest.displayName,
                       description: manifest.description ?? "", directory: packDir,
                       sheetURL: sheetURL, layout: layout)
    }

    /// 抽取某一状态的帧；默认缩放到伙伴显示尺寸，并**拷贝**为独立位图，避免整张精灵表被裁剪引用拖住。
    public func frames(
        pack: PetPack,
        state: PetState,
        maxWidth: Int = PetLibrary.companionFrameWidth,
        maxHeight: Int = PetLibrary.companionFrameHeight
    ) throws -> [CGImage] {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldCacheImmediately: false,
        ]
        guard let source = CGImageSourceCreateWithURL(pack.sheetURL as CFURL, sourceOptions as CFDictionary),
              let image = CGImageSourceCreateImageAtIndex(source, 0, sourceOptions as CFDictionary) else {
            throw PetPackError.missingSheet
        }
        let effective: PetState = Self.isCellEmpty(image, row: state.rawValue, col: 0) ? .idle : state
        let frames: [CGImage] = (0..<effective.frameCount).compactMap { col in
            guard let cell = image.cropping(to: CGRect(
                x: col * Self.cellWidth,
                y: effective.rawValue * Self.cellHeight,
                width: Self.cellWidth,
                height: Self.cellHeight
            )) else { return nil }
            return Self.copyScaled(cell, width: maxWidth, height: maxHeight)
        }
        // `image` 在此释放；返回的帧已是独立小图
        return frames
    }

    /// 设置页用：只取 idle 第一帧缩略图。
    public func previewThumbnail(pack: PetPack) throws -> CGImage {
        let frames = try frames(
            pack: pack,
            state: .idle,
            maxWidth: Self.previewFrameWidth,
            maxHeight: Self.previewFrameHeight
        )
        guard let first = frames.first else { throw PetPackError.missingSheet }
        return first
    }

    /// 把格子缩绘到独立位图，切断对整表的引用。
    static func copyScaled(_ cell: CGImage, width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.draw(cell, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    /// 把格子缩绘到 1×1 像素，平均 alpha 为 0 视为空格。
    static func isCellEmpty(_ image: CGImage, row: Int, col: Int) -> Bool {
        guard let cell = image.cropping(to: CGRect(x: col * cellWidth, y: row * cellHeight,
                                                   width: cellWidth, height: cellHeight)) else { return true }
        var pixel: [UInt8] = [0, 0, 0, 0]
        guard let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8,
                                  bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return true }
        ctx.interpolationQuality = .medium
        ctx.draw(cell, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel[3] == 0
    }
}
