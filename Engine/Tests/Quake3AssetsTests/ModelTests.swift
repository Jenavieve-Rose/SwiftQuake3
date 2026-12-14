// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Tests of models and fonts beyond id's traces: levels of detail that are missing or bad, and damage (T3.4, T3.6).
@Suite("Models and fonts")
struct ModelTests {
    /// The files of the trace of id's model loader.
    private let files: [String: [UInt8]]

    /// Reads the trace's files.
    ///
    /// - Throws: The file system's error when the fixture can't be read.
    init() throws {
        let steps = try ReferenceTrace(named: "assets-models.txt").steps.filter { $0.verb == "loose" }
        files = Dictionary(
            uniqueKeysWithValues: steps.map { step in
                (step.field(0).replacing("data/baseq3/", with: ""), Array(step.field(1).gameBytes.dropFirst()))
            })
    }

    /// Returns decoders over some files.
    ///
    /// - Parameters:
    ///   - contents: The files' contents by their paths.
    ///   - workspace: The folder to put them in.
    /// - Returns: The decoders.
    /// - Throws: The file system's error when a file can't be made.
    private func assets(_ contents: [String: [UInt8]], in workspace: TemporaryWorkspace) throws -> GameAssets {
        for (path, bytes) in contents { try workspace.write(Data(bytes), to: "data/baseq3/\(path)") }
        try workspace.write(Data("unbindall\n".utf8), to: "data/baseq3/default.cfg")
        return GameAssets(
            files: try GameFileSystem(
                folders: GameFolders(
                    data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home"))))
    }

    @Test("A lower level of detail that is missing or bad is left out, and the model still loads")
    func levels() throws {
        let gun = try #require(files["m/gun.md3"])
        let low = try #require(files["m/gun_2.md3"])
        let workspace = try TemporaryWorkspace()
        let assets = try assets(
            [
                "gap.md3": gun, "gap_2.md3": low, "bad.md3": gun, "bad_1.md3": Array(low.prefix(50)),
                "orphan_1.md3": low, "broken.md3": Array(gun.prefix(200)),
            ], in: workspace)
        let gap = assets.model(at: "gap.md3")
        #expect(gap.value?.models.map(\.frames.count) == [3, 1])
        #expect(gap.warnings.isEmpty)
        let bad = assets.model(at: "bad.md3")
        #expect(bad.value?.models.count == 1)
        #expect(bad.warnings.count == 1)
        #expect(bad.warnings.first?.contains("bad_1.md3") == true)
        #expect(assets.model(at: "orphan.md3").value == nil)
        #expect(assets.model(at: "orphan.md3").warnings.isEmpty)
        #expect(assets.model(at: "broken.md3").value == nil)
        #expect(assets.model(at: "broken.md3").warnings.count == 1)
    }

    @Test("A tag's frame stops at the last one, and packed normals point where they should")
    func tagsAndNormals() throws {
        let model = try MD3Model(contents: try #require(files["m/gun.md3"]), file: "gun.md3")
        #expect(model.tag(named: "tag_flash", frame: 99) == model.tag(named: "tag_flash", frame: 2))
        #expect(model.tag(named: "tag_flash", frame: -1) == nil)
        for vertex in model.surfaces.flatMap(\.vertices) {
            // The table's last step is a little short, so lengths are only near one.
            let length = (vertex.normal * vertex.normal).sum().squareRoot()
            #expect(abs(length - 1) < 0.01)
        }
    }

    @Test("Only version 15 is a model, and the error says where")
    func version() throws {
        var contents = try #require(files["m/gun.md3"])
        contents[4] = 14
        let error = #expect(throws: MalformedDataError.self) { try MD3Model(contents: contents, file: "old.md3") }
        #expect(error?.offset == 4)
        #expect(error?.file == "old.md3")
    }

    @Test("No cut or changed byte can crash the model decoder, and a cut one is refused")
    func damage() throws {
        let contents = try #require(files["m/gun_1.md3"])
        for count in contents.indices {
            #expect(throws: MalformedDataError.self) {
                try MD3Model(contents: Array(contents.prefix(count)), file: "cut.md3")
            }
        }
        for position in contents.indices {
            for value in [0x00, 0x7F, 0xFF] as [UInt8] {
                var damaged = contents
                damaged[position] = value
                _ = try? MD3Model(contents: damaged, file: "bad.md3")
            }
        }
    }

    @Test("A font is exactly as long as id's structure, and 0 points means 12")
    func fonts() throws {
        let font = try #require(files["fonts/fontImage_24.dat"])
        let workspace = try TemporaryWorkspace()
        let assets = try assets(
            ["fonts/fontImage_12.dat": font, "fonts/fontImage_8.dat": font.dropLast()], in: workspace)
        #expect(assets.font(ofSize: 0).value?.glyphs.count == FontAtlas.glyphCount)
        #expect(assets.font(ofSize: 8).value == nil)
        #expect(assets.font(ofSize: 8).warnings.count == 1)
        #expect(assets.font(ofSize: 48).warnings.isEmpty)
    }
}
