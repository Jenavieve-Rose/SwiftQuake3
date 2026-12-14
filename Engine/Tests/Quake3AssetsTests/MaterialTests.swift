// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Testing

/// Tests of material scripts beyond id's traces: where warnings point, and what id does badly (T3.5).
@Suite("Materials")
struct MaterialTests {
    /// Returns the materials of some scripts, for which every image exists.
    ///
    /// - Parameter texts: The scripts' texts. They are called `1.shader`, `2.shader` and so on.
    /// - Returns: The materials.
    private func library(_ texts: String...) -> MaterialLibrary {
        let scripts = texts.enumerated().map { index, text in
            MaterialScript(path: "\(index + 1).shader", contents: Array(text.utf8))
        }
        return MaterialLibrary(scripts: scripts) { _ in true }
    }

    @Test("A warning has the file and line of the bad word")
    func warningPlaces() throws {
        let library = library(
            "first\n{\n\t// a comment\n\tcull sideways\n\t{\n\t\tmap a.tga\n\t\trgbGen strange\n\t}\n}\n",
            "/* two\nlines */ second\n{\n\n\twibble\n}\n")
        let first = try #require(library.definition(named: "first"))
        #expect(first.isUsable)
        #expect(
            first.warnings.map(\.message) == [
                "WARNING: invalid cull parm 'sideways' in shader 'first'",
                "WARNING: unknown rgbGen parameter 'strange' in shader 'first'",
            ])
        #expect(first.warnings.map(\.file) == ["1.shader", "1.shader"])
        #expect(first.warnings.map(\.line) == [4, 7])
        let second = try #require(library.definition(named: "second"))
        #expect(!second.isUsable)
        #expect(second.warnings.map(\.file) == ["2.shader"])
        #expect(second.warnings.map(\.line) == [5])
    }

    @Test("Eight stages and four texture modifiers fit; one more makes the material unusable")
    func limits() throws {
        let stage = "{ map a.tga\n }\n"
        let eight = library("a\n{\n" + String(repeating: stage, count: 8) + "}\n").definition(named: "a")
        #expect(eight?.isUsable == true)
        #expect(eight?.stages.count == MaterialDefinition.maximumStageCount)
        let nine = library("a\n{\n" + String(repeating: stage, count: 9) + "}\n").definition(named: "a")
        #expect(nine?.isUsable == false)
        #expect(nine?.warnings.count == 1)
    }

    @Test("Numbers left out of a constant colour are zero")
    func shortColour() throws {
        let material = library("a\n{\n{\nmap a.tga\nrgbGen const ( 1 )\n}\n}\n").definition(named: "a")
        #expect(material?.stages.first?.colour == .constant(SIMD3(255, 0, 0)))
    }

    /// Returns the text of a material with one image.
    ///
    /// - Parameters:
    ///   - name: The material's name.
    ///   - image: The image's name without its ending.
    /// - Returns: The definition.
    private func definition(_ name: String, _ image: String) -> String {
        "\(name)\n{\n{\nmap \(image).tga\n}\n}\n"
    }

    @Test("Of two definitions the last file's counts, unless one is the first of its file")
    func order() throws {
        let first = definition("x", "x") + definition("a", "one")
        let last = definition("y", "y") + definition("a", "two") + definition("a", "three")
        let usual = library(first, last).definition(named: "A.tga")?.stages.first?.images.first
        #expect(usual?.source == .file("two.tga"))
        // id's table of names holds the first of each file before all others.
        let early = library(definition("a", "one"), last).definition(named: "a")?.stages.first?.images.first
        #expect(early?.source == .file("one.tga"))
    }

    @Test("No cut script can crash the parser")
    func cutScripts() {
        let text =
            "a\n{\nskyparms env/a 100 -\nfogparms ( 1 1 1 ) 2\ndeformVertexes wave 1 sin 1 2 3 4\n{\n"
            + "animMap 1 a.tga b.tga\ntcMod stretch sin 1 2 3 4\ntcGen vector ( 1 2 3 ) ( 4 5 6 )\n/* x */}\n}\n"
        for count in 0...text.utf8.count { _ = library(String(text.prefix(count)), "b\n{\n}\n") }
    }
}
