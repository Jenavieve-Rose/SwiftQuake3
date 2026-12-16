// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// The lightmap atlas (10.1): how lightmaps are packed, and that drawing from it gives the pixels of one texture
/// per lightmap, as id had.
@Suite("Lightmap atlas")
struct LightmapAtlasTests {
    /// Returns the levels of a texture made as the registry makes it.
    ///
    /// - Parameters:
    ///   - side: The width and height.
    ///   - isLightmap: `true` for a lightmap.
    ///   - isMipmapped: `true` for every level.
    /// - Returns: The levels.
    /// - Throws: `EngineError` from the upload.
    static func upload(side: Int, isLightmap: Bool = true, isMipmapped: Bool = false) throws -> TextureUpload {
        let settings = TextureSettings()
        return try TextureUpload(
            image: ImageData(width: side, height: side, pixels: [UInt8](repeating: 9, count: side * side * 4)),
            isMipmapped: isMipmapped, allowsPicmip: false, isLightmap: isLightmap, settings: settings,
            mappings: ColorMappings(settings: settings))
    }

    @Test("Ten lightmaps share a 512 × 512 page, filling rows from the top left; other textures keep their own")
    func packsInRows() throws {
        var uploads = try (0..<10).map { (TextureHandle(rawValue: 10 + $0), try Self.upload(side: 128)) }
        uploads.insert((TextureHandle(rawValue: 3), try Self.upload(side: 128, isLightmap: false)), at: 0)
        uploads.append((TextureHandle(rawValue: 30), try Self.upload(side: 128, isMipmapped: true)))
        let atlas = LightmapAtlas(uploads, largestSide: 2_048)
        #expect(atlas.pageSides == [512])
        #expect(atlas.cells.count == 10)
        #expect(atlas.cells[TextureHandle(rawValue: 3)] == nil && atlas.cells[TextureHandle(rawValue: 30)] == nil)
        let sixth = try #require(atlas.cells[TextureHandle(rawValue: 15)])
        #expect(sixth.page == 0 && sixth.origin == SIMD2(128, 128))
        #expect(sixth.window.transform == SIMD4(0.25, 0.25, 0.25, 0.25))
        #expect(sixth.window.bounds == SIMD4(0.5 / 128, 0.5 / 128, 127.5 / 128, 127.5 / 128))
    }

    @Test("Lightmaps past one page start another, as small as what is left needs")
    func startsPages() throws {
        let uploads = try (0..<300).map { (TextureHandle(rawValue: $0), try Self.upload(side: 128)) }
        let atlas = LightmapAtlas(uploads, largestSide: 2_048)
        #expect(atlas.pageSides == [2_048, 1_024])
        let last = try #require(atlas.cells[TextureHandle(rawValue: 299)])
        #expect(last.page == 1 && last.origin == SIMD2(3 * 128, 5 * 128))
        #expect(Set(atlas.cells.values.map { "\($0.page) \($0.origin)" }).count == 300)
    }

    @Test(
        "q3dm1 drawn from the atlas has the pixels of one texture per lightmap",
        .tags(.gpu, .retailData),
        .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
    func atlasMatchesOwnTextures() throws {
        let views: [(String, Vector3, Vector3)] = [
            ("intermission", Vector3(668, 2304, 128), Vector3(10, 270, 0)),
            ("spawn-1", Vector3(216, 1328, 50), Vector3(5, 0, 0)),
            ("spawn-3", Vector3(1052, 1432, 50), Vector3(5, 135, 0)),
            ("spawn-5", Vector3(1024, 1000, 50), Vector3(5, 90, 0)),
        ]
        let packed = try WorldViewProbe(width: 640, height: 480)
        let own = try WorldViewProbe(width: 640, height: 480, packsLightmaps: false)
        let lightmaps = try #require(packed.scene.materials?.lightmaps)
        let pages = Set(lightmaps.compactMap { packed.scene.cache[$0].map(ObjectIdentifier.init) })
        #expect(pages.count == 1, "q3dm1's lightmaps fit one page")
        for (name, origin, angles) in views {
            let view = WorldViewCapture.View(name: name, origin: origin, angles: angles, pixels: [])
            let a = try packed.draw(view, fieldOfView: SIMD2(90, 73.739792), time: 10_000)
            let b = try own.draw(view, fieldOfView: SIMD2(90, 73.739792), time: 10_000)
            let differences = zip(a, b).map { abs(Int($0) - Int($1)) }
            let worst = differences.max() ?? 0
            let changed = differences.filter { $0 > 0 }.count
            #expect(worst <= 1, "\(name): worst difference \(worst)")
            #expect(Double(changed) <= 0.001 * Double(differences.count), "\(name): \(changed) channels differ")
        }
    }

    @Test(
        "Coordinates past a lightmap's edge stay on its edge texel, never its neighbour's, as clamping to the edge did",
        .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"),
        arguments: [SIMD2<Float>(1.7, 0.5), SIMD2(-0.6, 0.5), SIMD2(0.5, 3), SIMD2(2, -2)])
    func clampsToCell(coordinates: SIMD2<Float>) throws {
        let device = try #require(GPUSupport.device)
        let surface = try OffscreenSurface(device: device, size: PixelSize(width: 4, height: 4))
        // A page of four 1 × 1 lightmaps: the one drawn is red, its neighbours green, blue and white.
        let harness = try MaterialDrawHarness(
            renderer: try MetalRenderer(device: device, surface: surface), second: [255, 255, 255, 255],
            firstPage: [[255, 0, 0, 255], [0, 255, 0, 255], [0, 0, 255, 255], [255, 255, 255, 255]],
            firstWindow: TextureWindow(cell: SIMD2(0, 0), across: 2, side: 1))
        let draw = MaterialDraw(key: PipelineKey(), depth: 0.5, colour: SIMD4(1, 1, 1, 1), texture: coordinates)
        #expect(try harness.render([draw], clear: SIMD4(0, 0, 0, 1)) == [255, 0, 0, 255])
    }
}
