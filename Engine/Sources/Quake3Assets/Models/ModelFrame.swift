// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
public import Quake3Foundation

/// The size of a model in one of its animation frames (`md3Frame_t`, `qfiles.h`).
///
/// ``MD3Model/frames`` has one for each frame. The renderer uses them to leave out what can't be seen and to
/// pick a level of detail.
///
/// ```swift
/// let reach = model.frames[entity.frame].radius
/// ```
public struct ModelFrame: Equatable, Sendable {
    /// The size of a frame in the file, in bytes.
    static let size = 56

    /// The box round the model, in world units from its origin.
    public let bounds: Bounds

    /// The centre of the sphere round the model, in world units from the model's origin.
    public let centre: Vector3

    /// The radius of the sphere round the model, in world units.
    public let radius: Float

    /// The name the modelling program gave the frame.
    ///
    /// Nothing uses it.
    public let name: String

    /// Reads a frame.
    ///
    /// - Parameter reader: The reader at the frame, which is consumed.
    /// - Throws: `MalformedDataError` when the frame is cut short.
    init(reading reader: inout BinaryReader) throws(MalformedDataError) {
        bounds = try reader.readBounds()
        centre = try reader.readVector()
        radius = try reader.readFloat()
        name = try reader.readText(width: 16)
    }
}

/// A named place on a model in one frame, where another model can be attached (`md3Tag_t`, `qfiles.h`).
///
/// A player's head sits on the torso's `tag_head`, and a weapon on its `tag_weapon`.
/// ``MD3Model/tag(named:frame:)`` finds one.
///
/// ```swift
/// let origin = parent.origin + parent.axis.forward * tag.origin.x
/// ```
public struct ModelTag: Equatable, Sendable {
    /// The size of a tag in the file, in bytes.
    static let size = 112

    /// The tag's name, such as `tag_weapon`.
    public let name: String

    /// The tag's position, in world units from the model's origin.
    public let origin: Vector3

    /// The directions the attached model faces.
    public let axis: Axis

    /// Reads a tag.
    ///
    /// - Parameter reader: The reader at the tag, which is consumed.
    /// - Throws: `MalformedDataError` when the tag is cut short.
    init(reading reader: inout BinaryReader) throws(MalformedDataError) {
        name = try reader.readText(width: GamePath.maximumLength)
        origin = try reader.readVector()
        axis = Axis(forward: try reader.readVector(), left: try reader.readVector(), up: try reader.readVector())
    }
}

/// A vertex of a model in one frame, as tightly packed as in the file (`md3XyzNormal_t`, `qfiles.h`).
///
/// Models have hundreds of thousands of them, so they stay packed and are worked out when they are drawn.
///
/// ```swift
/// let corner = vertex.position + entity.origin
/// ```
public struct ModelVertex: Equatable, Sendable {
    /// The size of a vertex in the file, in bytes.
    static let size = 8

    /// The size of one step of ``packedPosition``, in world units (`MD3_XYZ_SCALE`).
    public static let positionScale: Float = 1.0 / 64

    /// The position in steps of ``positionScale``.
    public let packedPosition: SIMD3<Int16>

    /// The direction the surface faces, as two angles where 256 is a full turn.
    ///
    /// The high byte is the angle round the z axis and the low byte the angle from it.
    public let packedNormal: UInt16

    /// Reads a vertex.
    ///
    /// - Parameter reader: The reader at the vertex, which is consumed.
    /// - Throws: `MalformedDataError` when the vertex is cut short.
    init(reading reader: inout BinaryReader) throws(MalformedDataError) {
        packedPosition = SIMD3(
            try reader.read(Int16.self), try reader.read(Int16.self), try reader.read(Int16.self))
        packedNormal = try reader.read(UInt16.self)
    }

    /// The position in world units from the model's origin.
    public var position: Vector3 { Vector3(packedPosition) * Self.positionScale }

    /// The direction the surface faces, of about unit length (`LerpMeshVertexes`, `tr_surface.c`).
    public var normal: Vector3 {
        let turn = Int(packedNormal >> 8) * 4
        let tilt = Int(packedNormal & 255) * 4
        let table = Self.sineTable
        return Vector3(
            table[(turn + 256) & 1023] * table[tilt], table[turn] * table[tilt], table[(tilt + 256) & 1023])
    }

    /// The sines id's renderer looks normals up in (`tr.sinTable`, `R_Init`, `tr_init.c`).
    ///
    /// The table divides the circle by 1,023, not 1,024, so its quarter turns are a little off. Normals have to
    /// carry the same error.
    private static let sineTable: [Float] = (0..<1024).map { index in
        let degrees = Float(index) * 360 / 1023
        return Float(sin(Double(degrees) * Double.pi / 180))
    }
}
