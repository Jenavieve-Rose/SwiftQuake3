// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Tests that a damaged map is refused with the place of the damage (T3.2).
@Suite("Damaged maps")
struct DamagedMapTests {
    /// One change to a good map, and where the error must be.
    struct Damage: Sendable, CustomTestStringConvertible {
        /// What is wrong.
        let testDescription: String

        /// The damaged lump.
        let lump: BSPLump

        /// The offset of the damage in the lump.
        let position: Int

        /// The number written there.
        let value: Int32

        /// Creates a damaged number.
        ///
        /// - Parameters:
        ///   - description: What is wrong.
        ///   - lump: The damaged lump.
        ///   - position: The offset of the number in the lump, which is also where the error must be.
        ///   - value: The number.
        init(_ description: String, _ lump: BSPLump, at position: Int, _ value: Int32) {
            testDescription = description
            self.lump = lump
            self.position = position
            self.value = value
        }
    }

    /// Damage whose place is the number that was changed.
    static let damages = [
        Damage("node's plane", .nodes, at: 0, 7), Damage("node's front", .nodes, at: 4, 1),
        Damage("node's back", .nodes, at: 8, -3), Damage("leaf's area", .leafs, at: 4, 256),
        Damage("leaf's surfaces", .leafs, at: 32, 4), Damage("leaf's brushes", .leafs, at: 40, 1),
        Damage("leaf's surface", .leafSurfaces, at: 8, 4), Damage("leaf's brush", .leafBrushes, at: 0, 1),
        Damage("model's surfaces", .models, at: 24, 1), Damage("model's brushes", .models, at: 32, -1),
        Damage("brush's sides", .brushes, at: 0, 1), Damage("brush's material", .brushes, at: 8, 3),
        Damage("side's plane", .brushSides, at: 8, -1), Damage("side's material", .brushSides, at: 12, 9),
        Damage("fog's brush", .fogs, at: 64, 1), Damage("fog's side", .fogs, at: 68, -2),
        Damage("surface's material", .surfaces, at: 0, 3), Damage("surface's fog", .surfaces, at: 4, 1),
        Damage("surface's kind", .surfaces, at: 8, 5), Damage("surface's vertices", .surfaces, at: 12, 10),
        Damage("surface's indexes", .surfaces, at: 20, 4), Damage("surface's lightmap", .surfaces, at: 28, -5),
        Damage("patch's size", .surfaces, at: 104 + 96, 4), Damage("rows of visibility", .visibility, at: 0, 1000),
        Damage("surface's corner", .indexes, at: 8, 4),
    ]

    /// Returns the error of decoding a map both ways, which must agree.
    ///
    /// - Parameter builder: The map.
    /// - Returns: The error.
    /// - Throws: An expectation's error when the map is accepted.
    private func error(_ builder: BSPBuilder) async throws -> MalformedDataError {
        let contents = builder.contents
        let error = try #require(throws: MalformedDataError.self) {
            try BSPFile(contents: contents, file: "maps/bad.bsp")
        }
        let parallel = await #expect(throws: MalformedDataError.self) {
            try await BSPFile.decodingInParallel(contents: contents, file: "maps/bad.bsp")
        }
        #expect(parallel == error)
        #expect(error.file == "maps/bad.bsp")
        return error
    }

    @Test("A bad number gives its file, lump and offset", arguments: damages)
    func badNumber(damage: Damage) async throws {
        var builder = BSPBuilder()
        builder.patch(damage.value, inLump: damage.lump.rawValue, at: damage.position)
        let error = try await error(builder)
        #expect(error.section.replacing(" ", with: "").lowercased() == "\(damage.lump)".lowercased())
        #expect(error.offset == builder.offset(ofLump: damage.lump.rawValue) + damage.position)
    }

    @Test(
        "A lump that isn't whole records is refused",
        arguments: Set(BSPLump.allCases).subtracting([.entities, .lightmaps, .lightGrid, .visibility]))
    func brokenRecord(lump: BSPLump) async throws {
        var builder = BSPBuilder()
        builder.lumps[lump.rawValue].append(0)
        let error = try await error(builder)
        #expect(error.section == "header")
        #expect(error.offset == 8 + lump.rawValue * 8)
    }

    @Test(
        "A map without materials, planes, nodes, leafs or models is refused",
        arguments: [BSPLump.materials, .planes, .nodes, .leafs, .models])
    func emptyLump(lump: BSPLump) async throws {
        var builder = BSPBuilder()
        builder.lumps[lump.rawValue].removeAll()
        _ = try await error(builder)
    }

    @Test("The header must have the magic word, version 46 and 17 lumps inside the file")
    func header() async throws {
        var builder = BSPBuilder()
        builder.version = 47
        #expect(try await error(builder).offset == 4)
        builder = BSPBuilder()
        builder.magic = "RBSP"
        #expect(try await error(builder).offset == 0)
        let contents = BSPBuilder().contents
        for count in [0, 3, 8, 143] {
            #expect(throws: MalformedDataError.self) {
                try BSPFile(contents: Array(contents.prefix(count)), file: "maps/short.bsp")
            }
        }
        // Without its last byte, only the last lump reaches past the end.
        let error = try #require(throws: MalformedDataError.self) {
            try BSPFile(contents: contents.dropLast(), file: "maps/short.bsp")
        }
        #expect(error.offset == 8 + BSPLump.visibility.rawValue * 8)
    }

    @Test("A node that is in the tree twice is refused instead of looping")
    func loopingTree() async throws {
        var builder = BSPBuilder()
        builder.patch(0, inLump: BSPLump.nodes.rawValue, at: 4)
        #expect(try await error(builder).section == "nodes")
    }

    @Test(
        "Broken entities give the offset of the damage",
        arguments: [
            ("{ \"a\" \"b\" } x", 11), ("{ \"a\" \"b\"", 9), ("{ \"a\" }", 1), ("{ \"a\"", 1), ("{", 1),
        ])
    func entities(text: String, offset: Int) async throws {
        var builder = BSPBuilder()
        builder.lumps[0] = .init(text.utf8)
        let error = try await error(builder)
        #expect(error.section == "entities")
        #expect(error.offset == BSPBuilder.headerSize + offset)
    }

    @Test("No cut or changed byte can crash the decoder")
    func everyByte() throws {
        // Without its light map the file is small, and nearly all that is left is numbers that matter.
        var builder = BSPBuilder()
        builder.lumps[BSPLump.lightmaps.rawValue].removeAll()
        let surfaceCount = builder.lumps[BSPLump.surfaces.rawValue].count / 104
        for surface in 0..<surfaceCount {
            builder.patch(-1, inLump: BSPLump.surfaces.rawValue, at: surface * 104 + 28)
        }
        let contents = builder.contents
        _ = try BSPFile(contents: contents, file: "maps/small.bsp")
        for position in contents.indices {
            for value in [0x00, 0x7F, 0xFF] as [UInt8] {
                var damaged = contents
                damaged[position] = value
                _ = try? BSPFile(contents: damaged, file: "maps/bad.bsp")
            }
        }
    }
}
