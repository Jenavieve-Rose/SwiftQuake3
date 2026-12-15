// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
public import Quake3FileSystem
public import Quake3Foundation

/// The fonts the game modules asked for, as the bytes of id's `fontInfo_t` (`RE_RegisterFont`, `tr_font.c`).
///
/// A font is a file drawn ahead of time, `fonts/fontImage_<size>.dat`, whose bytes are already a `fontInfo_t`:
/// 256 glyphs of 80 bytes, a scale and a name. id copies it, writes its own path over the name, and puts the
/// handle of each glyph's material in the glyph's `glyph` field, for every glyph but the last (`GLYPH_END` is
/// excluded); the game module then reads the structure from its memory. The port keeps the same bytes, so a
/// module sees exactly what id's renderer gave it. There is no FreeType in 1.32b's retail build, so a size
/// without a file gives no font.
///
/// ```swift
/// var fonts = FontRegistry()
/// let bytes = try fonts.register(pointSize: 16, files: assets.files, materials: &registry)
/// ```
public struct FontRegistry: Sendable {
    /// The size of id's `fontInfo_t` in bytes.
    public static let structureSize = glyphCount * glyphSize + 4 + nameSize

    /// The most fonts kept (`MAX_FONTS`).
    static let capacity = 6

    /// The glyphs in a font (`GLYPHS_PER_FONT`).
    static let glyphCount = 256

    /// The bytes of one glyph (`glyphInfo_t`).
    static let glyphSize = 80

    /// Where a glyph's `glyph` field is, from the glyph's start.
    static let handleOffset = 44

    /// Where a glyph's `shaderName` field is, from the glyph's start.
    static let materialNameOffset = 48

    /// The bytes of a glyph's material name (`shaderName[32]`).
    static let materialNameSize = 32

    /// The bytes of the font's name (`MAX_QPATH`).
    static let nameSize = 64

    /// The fonts registered, in order: each one's path and its finished bytes (`registeredFont`).
    private var fonts: [(path: String, bytes: [UInt8])] = []

    /// What was printed since the last ``takeNotices()``.
    private var notices: [ConsoleNotice] = []

    /// Creates an empty registry.
    public init() {}

    /// Returns the bytes of the font of a size, loading it and registering its glyphs' materials the first time.
    ///
    /// The font's own name, which id passes to FreeType, plays no part: only the size picks the file.
    ///
    /// - Parameters:
    ///   - pointSize: The size in points; 0 or less means 12.
    ///   - files: The game's files.
    ///   - materials: The materials, where each glyph's material is registered without mipmaps.
    /// - Returns: The ``structureSize`` bytes, or `nil` when there is no font: then id left the caller's structure
    ///   as it was, and printed why.
    /// - Throws: `EngineError.drop` when the file is in a damaged archive or a glyph's image is damaged.
    public mutating func register(
        pointSize: Int, files: GameFileSystem, materials: inout MaterialRegistry
    ) throws(EngineError) -> [UInt8]? {
        guard fonts.count < Self.capacity else {
            notices.append(ConsoleNotice("RE_RegisterFont: Too many fonts registered already.\n"))
            return nil
        }
        let path = "fonts/fontImage_\(pointSize <= 0 ? 12 : pointSize).dat"
        if let known = fonts.first(where: { $0.path.lowercased() == path.lowercased() }) { return known.bytes }
        let contents: [UInt8]?
        do {
            contents = try files.contents(of: path)
        } catch {
            throw EngineError.drop("\(error)")
        }
        guard var bytes = contents, bytes.count == Self.structureSize else {
            notices.append(ConsoleNotice("RE_RegisterFont: FreeType code not available\n"))
            return nil
        }
        // Q_strncpyz: the path, then zeros to the end of the field.
        let nameStart = Self.structureSize - Self.nameSize
        let name = Array(path.gameBytes.prefix(Self.nameSize - 1))
        bytes.replaceSubrange(
            nameStart..<Self.structureSize, with: name + Array(repeating: 0, count: Self.nameSize - name.count))
        for glyph in 0..<(Self.glyphCount - 1) {
            let start = glyph * Self.glyphSize
            let field = bytes[
                (start + Self.materialNameOffset)..<(start + Self.materialNameOffset + Self.materialNameSize)]
            let material = try materials.registerWithoutMipmaps(String(gameBytes: field.prefix { $0 != 0 }))
            let handle = UInt32(truncatingIfNeeded: material.rawValue)
            for byte in 0..<4 {
                bytes[start + Self.handleOffset + byte] = UInt8(truncatingIfNeeded: handle >> (8 * byte))
            }
        }
        fonts.append((path, bytes))
        return bytes
    }

    /// Returns what was printed since the last call, and forgets it.
    ///
    /// - Returns: The notices, in order.
    public mutating func takeNotices() -> [ConsoleNotice] {
        defer { notices = [] }
        return notices
    }

    /// Forgets every font, as a renderer restart does (`R_InitFreeType` sets `registeredFontCount` to 0).
    public mutating func removeAll() {
        fonts = []
    }
}
