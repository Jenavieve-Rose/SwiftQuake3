// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// One character of a font (`glyphInfo_t`, `q_shared.h`).
///
/// It says where the character is in an image and how far to move on after drawing it. Sizes are in pixels of
/// the font's own point size, before ``FontAtlas/scale``.
///
/// ```swift
/// x += Float(glyph.advance) * font.scale * size
/// ```
public struct FontGlyph: Equatable, Sendable {
    /// The size of a character in the file, in bytes.
    static let size = 80

    /// The number of rows the character takes.
    public let height: Int

    /// The distance from the line the text stands on up to the character's top.
    public let top: Int

    /// The distance from the line the text stands on to the character's bottom.
    public let bottom: Int

    /// The width of the character's picture.
    public let pitch: Int

    /// The distance from this character to the next.
    public let advance: Int

    /// The width of the character's part of the image.
    public let imageWidth: Int

    /// The height of the character's part of the image.
    public let imageHeight: Int

    /// The top left corner of the character's part of the image, where 1 is the whole image.
    public let minimumCoordinates: SIMD2<Float>

    /// The bottom right corner of the character's part of the image, where 1 is the whole image.
    public let maximumCoordinates: SIMD2<Float>

    /// The name of the material with the image, at most 31 bytes.
    public let materialName: String

    /// Reads a character.
    ///
    /// - Parameter reader: The reader at the character, which is consumed.
    /// - Throws: `MalformedDataError` when the character is cut short.
    init(reading reader: inout BinaryReader) throws(MalformedDataError) {
        height = Int(try reader.read(Int32.self))
        top = Int(try reader.read(Int32.self))
        bottom = Int(try reader.read(Int32.self))
        pitch = Int(try reader.read(Int32.self))
        advance = Int(try reader.read(Int32.self))
        imageWidth = Int(try reader.read(Int32.self))
        imageHeight = Int(try reader.read(Int32.self))
        minimumCoordinates = try reader.readPair()
        maximumCoordinates = try reader.readPair()
        // The number the renderer gives the material when it loads.
        try reader.skip(4)
        materialName = try reader.readText(width: 32)
    }
}

/// A font that was drawn into images ahead of time (`RE_RegisterFont`, `tr_font.c`).
///
/// The files are called `fonts/fontImage_<size>.dat`. Team Arena's menus use them; the base game draws its text
/// from plain images.
///
/// ```swift
/// let glyph = font.glyphs[Int(byte)]
/// ```
public struct FontAtlas: Equatable, Sendable {
    /// The number of characters in a font, one for each value of a byte (`GLYPHS_PER_FONT`).
    public static let glyphCount = 256

    /// The only size of file that is accepted (`sizeof( fontInfo_t )`).
    static let fileSize = glyphCount * FontGlyph.size + 4 + GamePath.maximumLength

    /// The characters, by the byte that stands for them.
    public let glyphs: [FontGlyph]

    /// What to multiply the characters' sizes by to get a font of one point.
    public let scale: Float

    /// The font's path.
    ///
    /// id writes it over the name in the file, so that a font is known by what it was asked for.
    public let name: String

    /// Decodes a font.
    ///
    /// - Parameters:
    ///   - contents: The whole file.
    ///   - file: The file's path, for error messages.
    /// - Throws: `MalformedDataError` when the file doesn't have the size of a font.
    public init(contents: [UInt8], file: String) throws(MalformedDataError) {
        var reader = BinaryReader(contents, file: file)
        guard contents.count == Self.fileSize else {
            throw reader.malformed("\(contents.count) bytes, not the \(Self.fileSize) of a font")
        }
        glyphs = try reader.readArray(Self.glyphCount) { reader throws(MalformedDataError) in
            try FontGlyph(reading: &reader)
        }
        scale = try reader.readFloat()
        name = file
    }
}
