// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation
import Testing

/// Cases of the text helpers that `text.txt` does not hold, and the published MD4 vectors.
@Suite("Text helpers")
struct GameTextTests {
    @Test("Every byte survives the trip through a string")
    func roundTripsBytes() {
        let bytes = Array(UInt8.min...UInt8.max)
        #expect(String(gameBytes: bytes).gameBytes == bytes)
        #expect(String(gameBytes: bytes).unicodeScalars.count == 256)
    }

    @Test("A character the game's fonts can't hold becomes a question mark")
    func replacesForeignCharacters() {
        #expect("a\u{20AC}\u{1F600}b".gameBytes == Array("a??b".utf8))
    }

    @Test("A carriage return and a line feed stay two bytes")
    func keepsLineEndings() {
        #expect("\r\n".gameBytes == [13, 10])
    }

    @Test(
        "A number is read from the front of the text, as atof reads it",
        arguments: [
            ("1.5", 1.5), ("  -2.25abc", -2.25), ("+3", 3), (".5", 0.5), ("5.", 5), ("1e3", 1000), ("1e", 1),
            ("1e+", 1), ("-.5e-1x", -0.05), ("", 0), ("abc", 0), ("-", 0), (".", 0), ("0x10", 0), ("nan", 0),
            ("inf", 0), ("1,5", 1), ("125 ", 125),
        ] as [(String, Float)]
    )
    func readsFloatPrefix(text: String, expected: Float) {
        #expect(text.floatPrefix == expected)
    }

    @Test(
        "An integer is read from the front of the text and clamped to 32 bits",
        arguments: [
            ("42", 42), (" \t-7.9", -7), ("+8x", 8), ("", 0), ("x1", 0), ("--1", 0), ("99999999999", .max),
            ("-99999999999999999999999", .min),
        ] as [(String, Int32)]
    )
    func readsIntegerPrefix(text: String, expected: Int32) {
        #expect(text.integerPrefix == expected)
    }

    @Test(
        "MD4 gives the digests of RFC 1320",
        arguments: [
            ("", "31d6cfe0d16ae931b73c59d7e0c089c0"),
            ("a", "bde52cb31de33e46245e05fbdbd6fb24"),
            ("abc", "a448017aaf21d8525fc10ae87aa6729d"),
            ("message digest", "d9130a8164549fe818874806e1c7014b"),
            ("abcdefghijklmnopqrstuvwxyz", "d79e1c308aa5bbcdeea8ed63df412da9"),
            (
                "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789",
                "043f8582f241db351ce627e153e7f0e4"
            ),
            (
                "12345678901234567890123456789012345678901234567890123456789012345678901234567890",
                "e33b4ddc9c38f2199c3e7b164fcc0536"
            ),
        ]
    )
    func digestsPublishedVectors(text: String, expected: String) {
        let digest = MD4.digest(of: Array(text.utf8))
        #expect(digest.map { String($0 >> 4, radix: 16) + String($0 & 15, radix: 16) }.joined() == expected)
    }

    @Test(
        "An extension is added only to a name without one",
        arguments: [
            ("autoexec", "autoexec.cfg"), ("a.b/c", "a.b/c.cfg"), ("x.cfg", "x.cfg"), ("", ".cfg"),
            (".cfg", ".cfg.cfg"), ("dir/.cfg", "dir/.cfg"),
        ]
    )
    func addsDefaultExtension(path: String, expected: String) {
        #expect(GamePath.adding(defaultExtension: ".cfg", to: path) == expected)
    }

    @Test("An info string at its limit is refused, and a failed set has already removed the old value")
    func limitsInfoStrings() throws {
        #expect(throws: EngineError.self) { try InfoString(String(repeating: "x", count: 1024)) }
        #expect(throws: EngineError.self) { try InfoString(String(repeating: "x", count: 8192), size: .big) }
        var info = try InfoString("\\a\\1\\b\\2")
        // "\a\" and the value are then exactly 1,024 bytes with "\b\2": id's copy runs one byte over its buffer.
        let value = String(repeating: "x", count: 1024 - 4 - 3)
        #expect(throws: InfoStringError.tooLong(.standard)) { try info.setValue(value, forKey: "a") }
        #expect(info.text == "\\b\\2")
        try info.setValue(String(value.dropLast()), forKey: "a")
        #expect(info.text.utf8.count == 1023)
    }

    @Test("Paths are ordered without case, and the kinds of separator are alike")
    func comparesPaths() {
        #expect(GamePath.compare("PAK2.pk3", "pak10.pk3") == .orderedDescending)
        #expect(GamePath.compare("Maps\\a:b", "maps/A/B") == .orderedSame)
        #expect(GamePath.compare("\u{E9}", "a") == .orderedAscending)
        #expect(GamePath.withSlashes("a\\b:c/d") == "a/b/c/d")
    }

    @Test("A number keeps its 64 bits when asked to")
    func readsDoubles() {
        #expect("0.1 rest".doublePrefix == 0.1)
        #expect("0.1".floatPrefix == Float(0.1))
        #expect("none".doublePrefix == 0)
    }
}
