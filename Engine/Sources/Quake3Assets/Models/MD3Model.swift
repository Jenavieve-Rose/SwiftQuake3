// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A model made of animation frames, version 15 (`md3Header_t`, `qfiles.h`; `R_LoadMD3`, `tr_model.c`).
///
/// Weapons, items, the parts of players and everything else that moves are MD3 models. A frame has a position
/// for each vertex and each tag, and the renderer blends two frames. ``ModelLevels`` holds a model with its
/// less detailed versions, and ``GameAssets/model(at:)`` loads those.
///
/// ```swift
/// let model = try MD3Model(contents: bytes, file: "models/weapons2/shotgun/shotgun.md3")
/// let muzzle = model.tag(named: "tag_flash", frame: 0)
/// ```
public struct MD3Model: Equatable, Sendable {
    /// The version of Quake III Arena's models (`MD3_VERSION`).
    static let version: Int32 = 15

    /// The most vertices a surface can have (`SHADER_MAX_VERTEXES`, `tr_local.h`).
    static let maximumVertexCount = 1000

    /// The most triangles a surface can have (`SHADER_MAX_INDEXES` / 3).
    static let maximumTriangleCount = 2000

    /// The frames, at least one.
    public let frames: [ModelFrame]

    /// The tags of all frames: every tag of frame 0, then every tag of frame 1, and so on.
    public let tags: [ModelTag]

    /// The number of tags in each frame.
    public let tagCount: Int

    /// The parts of the model that each have their own material.
    ///
    /// A model can have tags only, as the hands of the player's view do.
    public let surfaces: [ModelSurface]

    /// Decodes a model.
    ///
    /// - Parameters:
    ///   - contents: The whole file.
    ///   - file: The file's path, for error messages.
    /// - Throws: `MalformedDataError` when the file isn't a version 15 model, has no frames, or refers to
    ///   something outside it.
    public init(contents: [UInt8], file: String) throws(MalformedDataError) {
        var header = BinaryReader(contents, file: file)
        let whole = header
        guard try header.readText(width: 4) == "IDP3" else { throw whole.malformed("not a model: no IDP3") }
        let beforeVersion = header
        let version = try header.read(Int32.self)
        guard version == Self.version else {
            throw beforeVersion.malformed("version \(version), not \(Self.version)")
        }
        try header.skip(GamePath.maximumLength + 4)
        let beforeCounts = header
        let frameCount = Int(try header.read(Int32.self))
        let tagCount = Int(try header.read(Int32.self))
        let surfaceCount = Int(try header.read(Int32.self))
        try header.skip(4)
        let framesStart = Int(try header.read(Int32.self))
        let tagsStart = Int(try header.read(Int32.self))
        let surfacesStart = Int(try header.read(Int32.self))
        guard frameCount >= 1 else { throw beforeCounts.malformed("the model has no frames") }
        guard tagCount >= 0, surfaceCount >= 0 else {
            throw beforeCounts.malformed("\(tagCount) tags and \(surfaceCount) surfaces")
        }

        // `section` refuses a count that the file can't hold, so nothing is reserved for a false one. The counts
        // have 32 bits, and no product of two can overflow 64.
        var frameReader = try whole.section("frames", at: framesStart, count: frameCount * ModelFrame.size)
        frames = try frameReader.readArray(frameCount) { reader throws(MalformedDataError) in
            try ModelFrame(reading: &reader)
        }
        self.tagCount = tagCount
        var tagReader = try whole.section(
            "tags", at: tagCount == 0 ? 0 : tagsStart, count: frameCount * tagCount * ModelTag.size)
        tags = try tagReader.readArray(frameCount * tagCount) { reader throws(MalformedDataError) in
            try ModelTag(reading: &reader)
        }
        var surfaces: [ModelSurface] = []
        var start = surfacesStart
        for index in 0..<surfaceCount {
            let (surface, size) = try ModelSurface.reading(
                whole, at: start, name: "surface \(index)", frameCount: frameCount)
            surfaces.append(surface)
            start += size
        }
        self.surfaces = surfaces
    }

    /// Returns a tag in one frame (`R_GetTag`, `tr_model.c`).
    ///
    /// ```swift
    /// let hand = torso.tag(named: "tag_weapon", frame: torsoFrame)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The tag's name, in its exact case.
    ///   - frame: The frame. A number past the last frame means the last one.
    /// - Returns: The tag, or `nil` when the model has none of that name or `frame` is negative.
    public func tag(named name: String, frame: Int) -> ModelTag? {
        guard frame >= 0 else { return nil }
        let start = min(frame, frames.count - 1) * tagCount
        return tags[start..<(start + tagCount)].first { $0.name == name }
    }
}

extension BinaryReader {
    /// Reads a number of records.
    ///
    /// The caller has checked that they fit in this reader's data.
    ///
    /// - Parameters:
    ///   - count: The number of records.
    ///   - read: Called for each with the reader at its start. Reads the whole record and returns its value.
    /// - Returns: The records in file order.
    /// - Throws: The error of `read`.
    mutating func readArray<Element>(
        _ count: Int, reading read: (inout BinaryReader) throws(MalformedDataError) -> Element
    ) throws(MalformedDataError) -> [Element] {
        var elements: [Element] = []
        elements.reserveCapacity(min(count, remaining))
        for _ in 0..<count { elements.append(try read(&self)) }
        return elements
    }
}
