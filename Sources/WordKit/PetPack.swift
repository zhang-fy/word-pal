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
        guard let source = CGImageSourceCreateWithURL(sheetURL as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw PetPackError.missingSheet }
        let layout: PetLayout
        switch (image.width, image.height) {
        case (1536, 1872): layout = .v1
        case (1536, 2288): layout = .v2
        default: throw PetPackError.badImageSize(image.width, image.height)
        }
        guard image.alphaInfo != .none else { throw PetPackError.noAlpha }
        // idle 行（第 0 行）6 格必须非全透明
        for col in 0..<PetState.idle.frameCount where Self.isCellEmpty(image, row: 0, col: col) {
            throw PetPackError.emptyIdleRow
        }
        return PetPack(id: manifest.id, displayName: manifest.displayName,
                       description: manifest.description ?? "", directory: packDir,
                       sheetURL: sheetURL, layout: layout)
    }

    public func frames(pack: PetPack, state: PetState) throws -> [CGImage] {
        guard let source = CGImageSourceCreateWithURL(pack.sheetURL as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw PetPackError.missingSheet }
        let effective: PetState = Self.isCellEmpty(image, row: state.rawValue, col: 0) ? .idle : state
        return (0..<effective.frameCount).compactMap { col in
            image.cropping(to: CGRect(x: col * Self.cellWidth, y: effective.rawValue * Self.cellHeight,
                                      width: Self.cellWidth, height: Self.cellHeight))
        }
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
