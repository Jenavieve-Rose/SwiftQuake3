// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A corner of a polygon added to a scene (`polyVert_t`, `tr_types.h`).
///
/// ```swift
/// let corner = PolygonVertex(position: point, textureCoordinates: SIMD2(0, 1), colour: SIMD4(255, 255, 255, 255))
/// ```
public struct PolygonVertex: Equatable, Sendable {
    /// The size of the structure in a module's memory, in bytes.
    public static let size = 24

    /// Where the corner is.
    public var position: Vector3

    /// The texture's coordinates at the corner.
    public var textureCoordinates: SIMD2<Float>

    /// The red, green, blue and alpha at the corner.
    public var colour: SIMD4<UInt8>

    /// Creates a corner.
    ///
    /// - Parameters:
    ///   - position: Where the corner is.
    ///   - textureCoordinates: The texture's coordinates at the corner.
    ///   - colour: The red, green, blue and alpha at the corner.
    public init(position: Vector3, textureCoordinates: SIMD2<Float>, colour: SIMD4<UInt8>) {
        self.position = position
        self.textureCoordinates = textureCoordinates
        self.colour = colour
    }

    /// Creates a corner from the bytes of id's structure.
    ///
    /// - Parameter reader: A reader at the structure's first word, left after its last.
    public init(reading reader: inout MemoryWords) {
        position = reader.vector()
        textureCoordinates = SIMD2(reader.float(), reader.float())
        let bytes = reader.bytes(4)
        colour = SIMD4(bytes[0], bytes[1], bytes[2], bytes[3])
    }

    /// Appends the bytes of id's structure.
    ///
    /// - Parameter writer: The writer.
    public func write(to writer: inout WordWriter) {
        writer.append(position)
        writer.append(textureCoordinates.x)
        writer.append(textureCoordinates.y)
        writer.append(raw: [colour.x, colour.y, colour.z, colour.w])
    }
}

/// A place and a direction on a model, such as where a weapon is held (`orientation_t`, `q_shared.h`).
///
/// ```swift
/// let hand = renderer.interpolateTag(of: torso, from: 3, to: 4, fraction: 0.5, named: "tag_weapon")
/// ```
public struct TagOrientation: Equatable, Sendable {
    /// Where the tag is, in the model's space.
    public var origin: Vector3

    /// Which way the tag faces.
    public var axis: Axis

    /// The orientation of a tag that isn't there: the origin, with the identity axis (`AxisClear`).
    public static let none = TagOrientation(origin: .zero, axis: .identity)

    /// Creates an orientation.
    ///
    /// - Parameters:
    ///   - origin: Where the tag is.
    ///   - axis: Which way it faces.
    public init(origin: Vector3, axis: Axis) {
        self.origin = origin
        self.axis = axis
    }

    /// The bytes of id's structure: the origin, then the axis.
    public var words: [UInt8] {
        var writer = WordWriter()
        writer.append(origin)
        writer.append(axis)
        return writer.bytes
    }
}

/// A piece of a mark projected onto the world, as id's `markFragment_t` gives it (`tr_types.h`).
///
/// ```swift
/// let fragment = MarkFragment(firstPoint: 0, pointCount: 4)
/// ```
public struct MarkFragment: Equatable, Sendable {
    /// The index of the fragment's first point in the points given back with it.
    public var firstPoint: Int32

    /// The number of its points.
    public var pointCount: Int32

    /// Creates a fragment.
    ///
    /// - Parameters:
    ///   - firstPoint: The index of its first point.
    ///   - pointCount: The number of its points.
    public init(firstPoint: Int32, pointCount: Int32) {
        self.firstPoint = firstPoint
        self.pointCount = pointCount
    }
}
