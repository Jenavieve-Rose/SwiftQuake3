// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// Fonts (chunk 9.6, `RE_RegisterFont`): the file's bytes come back as id's `fontInfo_t`, with id's path for a
/// name and each glyph's material handle, and the limits and messages are id's.
@Suite("Font registry")
struct FontRegistryTests {
    /// Returns the bytes of a font file whose glyph `i` uses the material `fonts/g<i % 3>`, stores 0x7777 as its
    /// handle and has `i` as its height; the file's own name is `junk`.
    ///
    /// - Returns: ``FontRegistry/structureSize`` bytes.
    static func fontFile() -> [UInt8] {
        var bytes: [UInt8] = []
        for glyph in 0..<256 {
            var record = [UInt8](repeating: 0, count: 80)
            record[0] = UInt8(glyph)
            record[44] = 0x77
            record[45] = 0x77
            let name = Array("fonts/g\(glyph % 3)".utf8)
            record.replaceSubrange(48..<(48 + name.count), with: name)
            // Bytes after the name's end, which id copies as they are.
            record[79] = 0xEE
            bytes += record
        }
        bytes += [0, 0, 0x80, 0x3F]
        var name = [UInt8](repeating: 0xAB, count: 64)
        name.replaceSubrange(0..<4, with: Array("junk".utf8))
        return bytes + name
    }

    /// Makes a game folder with `fonts/fontImage_12.dat` and `fonts/fontImage_16.dat`, and a registry over it.
    ///
    /// - Returns: The folder, its files and the materials.
    /// - Throws: The file system's or the registries' errors.
    private func makeScene() throws -> (TemporaryWorkspace, GameFileSystem, MaterialRegistry) {
        let workspace = try TemporaryWorkspace()
        _ = try workspace.write(Data("unbindall\n".utf8), to: "data/baseq3/default.cfg")
        for size in [12, 16] {
            _ = try workspace.write(Data(Self.fontFile()), to: "data/baseq3/fonts/fontImage_\(size).dat")
        }
        _ = try workspace.write(Data([1, 2, 3]), to: "data/baseq3/fonts/fontImage_20.dat")
        let files = try GameFileSystem(
            folders: GameFolders(
                data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
        let assets = GameAssets(files: files)
        let textures = try TextureRegistry(settings: TextureSettings(), assets: assets)
        let materials = try MaterialRegistry(
            settings: MaterialSettings(), textures: textures, library: try assets.materials())
        return (workspace, files, materials)
    }

    @Test("The file comes back with id's path as its name and a material handle in every glyph but the last")
    func fontBytes() throws {
        var (workspace, files, materials) = try makeScene()
        _ = workspace
        var fonts = FontRegistry()
        let bytes = try #require(try fonts.register(pointSize: 0, files: files, materials: &materials))
        #expect(bytes.count == 20_548)
        var expected = Self.fontFile()
        let handles = try (0..<3).map { index in try materials.registerWithoutMipmaps("fonts/g\(index)").rawValue }
        for glyph in 0..<255 {
            let handle = UInt32(handles[glyph % 3])
            for byte in 0..<4 { expected[glyph * 80 + 44 + byte] = UInt8(truncatingIfNeeded: handle >> (8 * byte)) }
        }
        let name = Array("fonts/fontImage_12.dat".utf8)
        expected.replaceSubrange(20_484..<20_548, with: name + Array(repeating: 0, count: 64 - name.count))
        #expect(bytes == expected)
        // Glyph 255 keeps the file's number.
        #expect(bytes[255 * 80 + 44] == 0x77)
        #expect(fonts.takeNotices().isEmpty)
    }

    @Test("A size registered before comes back from memory; a missing or wrong-sized file gives no font")
    func cacheAndMissing() throws {
        var (workspace, files, materials) = try makeScene()
        _ = workspace
        var fonts = FontRegistry()
        let first = try fonts.register(pointSize: 12, files: files, materials: &materials)
        let count = materials.count
        #expect(try fonts.register(pointSize: -3, files: files, materials: &materials) == first)
        #expect(materials.count == count)
        #expect(try fonts.register(pointSize: 24, files: files, materials: &materials) == nil)
        #expect(try fonts.register(pointSize: 20, files: files, materials: &materials) == nil)
        #expect(
            fonts.takeNotices().map(\.text)
                == Array(
                    repeating: "RE_RegisterFont: FreeType code not available\n", count: 2))
    }

    @Test("A seventh font is refused even when it was registered, as id checks MAX_FONTS first")
    func capacity() throws {
        var (workspace, files, materials) = try makeScene()
        _ = workspace
        for size in [12, 16, 20, 24, 28, 32, 36] {
            _ = try workspace.write(Data(Self.fontFile()), to: "data/baseq3/fonts/fontImage_\(size).dat")
        }
        files = try GameFileSystem(
            folders: GameFolders(
                data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
        var fonts = FontRegistry()
        for size in [12, 16, 20, 24, 28, 32] {
            #expect(try fonts.register(pointSize: size, files: files, materials: &materials) != nil)
        }
        #expect(try fonts.register(pointSize: 12, files: files, materials: &materials) == nil)
        #expect(try fonts.register(pointSize: 36, files: files, materials: &materials) == nil)
        #expect(
            fonts.takeNotices().map(\.text)
                == Array(
                    repeating: "RE_RegisterFont: Too many fonts registered already.\n", count: 2))
    }
}
