import Foundation
import Testing
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import WordKit

@Suite final class PetPackTests: Sendable {
    let tmp: URL

    init() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: tmp)
    }

    /// 生成 w×h 精灵图；filledRows 里的行画不透明色块，其余全透明。
    private func makeSheet(width: Int, height: Int, filledRows: [Int]) throws -> URL {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for row in filledRows {
            ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            // CGContext 原点在左下，行号从上往下换算
            ctx.fill(CGRect(x: 0, y: height - (row + 1) * 208, width: width, height: 208))
        }
        let image = ctx.makeImage()!
        let url = tmp.appendingPathComponent("spritesheet.png")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        #expect(CGImageDestinationFinalize(dest))
        return url
    }

    private func makePack(id: String, sheet: URL) throws -> URL {
        let dir = tmp.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let manifest = """
        {"id":"\(id)","displayName":"Test Pet","description":"test","spritesheetPath":"spritesheet.png"}
        """
        try manifest.write(to: dir.appendingPathComponent("pet.json"), atomically: true, encoding: .utf8)
        try FileManager.default.copyItem(at: sheet, to: dir.appendingPathComponent("spritesheet.png"))
        return dir
    }

    @Test func testScanValidV1Pack() throws {
        let sheet = try makeSheet(width: 1536, height: 1872, filledRows: [0, 3, 4])
        _ = try makePack(id: "test-pet", sheet: sheet)
        let packs = PetLibrary(directory: tmp).scan()
        #expect(packs.count == 1)
        #expect(packs[0].displayName == "Test Pet")
        #expect(packs[0].layout == .v1)
    }

    @Test func testRejectsWrongSize() throws {
        let sheet = try makeSheet(width: 1000, height: 1000, filledRows: [0])
        let dir = try makePack(id: "bad-size", sheet: sheet)
        #expect(throws: PetPackError.badImageSize(1000, 1000)) {
            try PetLibrary(directory: tmp).validate(directory: dir)
        }
    }

    @Test func testRejectsMissingManifest() throws {
        let dir = tmp.appendingPathComponent("no-manifest")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        #expect(throws: PetPackError.missingManifest) {
            try PetLibrary(directory: tmp).validate(directory: dir)
        }
    }

    @Test func testFrameCountsAndIdleFallback() throws {
        let sheet = try makeSheet(width: 1536, height: 1872, filledRows: [0])
        let dir = try makePack(id: "idle-only", sheet: sheet)
        let pack = try PetLibrary(directory: tmp).validate(directory: dir)
        let lib = PetLibrary(directory: tmp)
        let idle = try lib.frames(pack: pack, state: .idle)
        #expect(idle.count == 6)
        #expect(idle[0].width == PetLibrary.companionFrameWidth)
        #expect(idle[0].height == PetLibrary.companionFrameHeight)
        // waving 行全透明 → 回退 idle 的 6 帧
        #expect(try lib.frames(pack: pack, state: .waving).count == 6)
        let thumb = try lib.previewThumbnail(pack: pack)
        #expect(thumb.width == PetLibrary.previewFrameWidth)
        #expect(thumb.height == PetLibrary.previewFrameHeight)
    }

    @Test func testV2LayoutDetected() throws {
        let sheet = try makeSheet(width: 1536, height: 2288, filledRows: [0])
        let dir = try makePack(id: "v2-pet", sheet: sheet)
        let pack = try PetLibrary(directory: tmp).validate(directory: dir)
        #expect(pack.layout == .v2)
    }
}
