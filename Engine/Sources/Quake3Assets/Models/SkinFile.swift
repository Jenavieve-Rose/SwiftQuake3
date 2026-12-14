// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A list of materials for the parts of a model (`RE_RegisterSkin`, `tr_image.c`).
///
/// One model can look different with each of its skins, such as the red and blue team's. A file has a line for
/// each part: the part's name, a comma and the material.
///
/// ```swift
/// let skin = SkinFile(text: bytes)
/// let material = skin.materialName(forSurface: surface.name)
/// ```
public struct SkinFile: Equatable, Sendable {
    /// A part of a model and the material the skin gives it (`skinSurface_t`, `tr_local.h`).
    ///
    /// ``SkinFile/surfaces`` lists them in file order.
    public struct Surface: Equatable, Sendable {
        /// The part's name in lower case, at most 63 bytes.
        public let name: String

        /// The material's name, which is empty when the file ends after the part's name.
        public let materialName: String
    }

    /// The parts in file order, without the model's tags.
    ///
    /// An empty list makes the file useless, and id then uses its default skin.
    public let surfaces: [Surface]

    /// Reads a skin.
    ///
    /// Any text is one, however little sense it makes.
    ///
    /// - Parameter text: The file's contents. A zero byte ends them.
    public init(text: [UInt8]) {
        var words = SkinWords(text)
        var surfaces: [Surface] = []
        while let word = words.next(), !word.isEmpty {
            words.skipComma()
            // id looks for the tag in the word as it is, before the name is cut and turned to lower case.
            if word.containsTagPrefix { continue }
            let name = word.prefix(GamePath.maximumLength - 1).map(\.lowercasedASCII)
            surfaces.append(
                Surface(name: String(gameBytes: name), materialName: String(gameBytes: words.next() ?? [])))
        }
        self.surfaces = surfaces
    }

    /// Returns the material the skin gives a part of a model.
    ///
    /// ```swift
    /// skin.materialName(forSurface: "h_head")  // "models/players/sarge/red.tga"
    /// ```
    ///
    /// - Parameter surface: The part's ``ModelSurface/name``.
    /// - Returns: The first material listed for it, or `nil` when the skin doesn't have the part.
    public func materialName(forSurface surface: String) -> String? {
        surfaces.first { $0.name == surface }?.materialName
    }
}

/// A reader of a skin's words, which end at a comma as well as at whitespace (`CommaParse`, `tr_image.c`).
///
/// Comments and quotes work as in other scripts.
private struct SkinWords {
    /// The text, up to its first zero byte.
    private let bytes: [UInt8]

    /// The position of the next byte.
    private var position = 0

    /// Creates a reader at the start of a skin.
    ///
    /// - Parameter text: The skin's text.
    init(_ text: [UInt8]) { bytes = Array(text.prefix { $0 != 0 }) }

    /// Returns the next word.
    ///
    /// - Returns: The word, which is empty when it is too long or is an empty pair of quotes, or `nil` at the end.
    mutating func next() -> [UInt8]? {
        skipWhitespaceAndComments()
        guard position < bytes.count else { return nil }
        if bytes[position] == UInt8(ascii: "\"") {
            let start = position + 1
            let end = bytes[start...].firstIndex(of: UInt8(ascii: "\"")) ?? bytes.count
            position = min(end + 1, bytes.count)
            return Array(bytes[start..<end].prefix(ScriptTokenizer.maximumTokenLength))
        }
        let start = position
        // The first byte belongs to the word whatever it is, a comma included.
        position += 1
        while position < bytes.count, !bytes[position].isGameWhitespace, bytes[position] != UInt8(ascii: ",") {
            position += 1
        }
        return position - start < ScriptTokenizer.maximumTokenLength ? Array(bytes[start..<position]) : []
    }

    /// Moves past a comma if one comes next.
    mutating func skipComma() {
        if position < bytes.count, bytes[position] == UInt8(ascii: ",") { position += 1 }
    }

    /// Moves to the next byte that belongs to a word.
    private mutating func skipWhitespaceAndComments() {
        while position < bytes.count {
            if bytes[position].isGameWhitespace {
                position += 1
            } else if bytes[position...].starts(with: "//".utf8) {
                position = bytes[position...].firstIndex(of: UInt8(ascii: "\n")) ?? bytes.count
            } else if bytes[position...].starts(with: "/*".utf8) {
                // Like id, this takes the star of the opening for that of the closing in `/*/`.
                while position < bytes.count, !bytes[position...].starts(with: "*/".utf8) { position += 1 }
                position = min(position + 2, bytes.count)
            } else {
                return
            }
        }
    }
}

extension [UInt8] {
    /// A Boolean value that indicates whether `tag_` occurs in the word.
    ///
    /// - Complexity: O(*n*), where *n* is the length of the word.
    fileprivate var containsTagPrefix: Bool { indices.contains { self[$0...].starts(with: "tag_".utf8) } }
}
