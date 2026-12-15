// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A material named by a map, with the flags the map compiler gave it (`dshader_t`, `qfiles.h`).
///
/// Brush sides and surfaces refer to these by index. How the material looks comes from the
/// ``MaterialLibrary``, under the same name.
///
/// ```swift
/// let side = map.brushSides[brush.sides.lowerBound]
/// if map.materials[side.materialIndex].surfaceFlags.contains(.slick) { slide() }
/// ```
public struct MapMaterial: Equatable, Sendable {
    /// The material's name, such as `textures/base_wall/basewall03`, without an extension.
    public let name: String

    /// What the material's surfaces are like.
    public let surfaceFlags: SurfaceFlags

    /// What fills the brushes of this material.
    public let contents: ContentFlags

    /// Reads a material from its lump.
    ///
    /// - Parameter reader: The reader at the record, which is consumed.
    /// - Throws: `MalformedDataError` when the record is cut short.
    init(reading reader: inout BinaryReader) throws(MalformedDataError) {
        name = try reader.readText(width: GamePath.maximumLength)
        surfaceFlags = SurfaceFlags(rawValue: try reader.read(UInt32.self))
        contents = ContentFlags(rawValue: try reader.read(UInt32.self))
    }
}

/// An inner node of the tree that divides the world in two by a plane (`dnode_t`, `qfiles.h`).
///
/// To find the leaf a point is in, start at node 0 of ``BSPFile/nodes`` and follow ``front`` or ``back``.
/// ``BSPFile`` has checked that every child exists and that following them always ends at a leaf.
///
/// ```swift
/// let node = map.nodes[index]
/// let plane = map.planes[node.planeIndex]
/// let next = point.dot(plane.normal) >= plane.distance ? node.front : node.back
/// ```
public struct MapNode: Equatable, Sendable {
    /// What lies on one side of a node's plane.
    ///
    /// The file stores a node's index as it is and a leaf's as −1 − index.
    public enum Child: Equatable, Sendable {
        /// Another node, by its index in ``BSPFile/nodes``.
        case node(Int)

        /// A leaf, by its index in ``BSPFile/leafs``.
        case leaf(Int)
    }

    /// The index in ``BSPFile/planes`` of the plane that divides the node.
    public let planeIndex: Int

    /// The side the plane's normal points to.
    public let front: Child

    /// The side the plane's normal points away from.
    public let back: Child

    /// The box round everything in the node, in world units.
    public let bounds: Bounds

    /// Reads a node from its lump.
    ///
    /// - Parameters:
    ///   - reader: The reader at the record, which is consumed.
    ///   - directory: The file's directory, for checking indexes.
    /// - Throws: `MalformedDataError` when an index is bad.
    init(reading reader: inout BinaryReader, in directory: BSPDirectory) throws(MalformedDataError) {
        planeIndex = try directory.index(into: .planes, from: &reader)
        front = try Self.child(from: &reader, in: directory)
        back = try Self.child(from: &reader, in: directory)
        bounds = try reader.readWholeBounds()
    }

    /// Reads one of a node's children.
    ///
    /// - Parameters:
    ///   - reader: The reader at the child's number, which is consumed.
    ///   - directory: The file's directory.
    /// - Returns: The child.
    /// - Throws: `MalformedDataError` when there is no such node or leaf.
    private static func child(
        from reader: inout BinaryReader, in directory: BSPDirectory
    ) throws(MalformedDataError) -> Child {
        let start = reader
        let number = Int(try reader.read(Int32.self))
        let (lump, index) = number >= 0 ? (BSPLump.nodes, number) : (.leafs, -1 - number)
        guard index < directory.count(of: lump) else {
            throw start.malformed("\(index) is not one of the \(directory.count(of: lump)) \(lump.name)")
        }
        return number >= 0 ? .node(index) : .leaf(index)
    }
}

/// A region of the world at the end of the tree (`dleaf_t`, `qfiles.h`).
///
/// A leaf lists the surfaces to draw when it can be seen and the brushes to test when something is in it.
/// Both ranges point into lists of indexes, because a surface or brush can touch many leafs.
///
/// ```swift
/// for entry in leaf.surfaces { draw(map.surfaces[map.leafSurfaces[entry]]) }
/// ```
public struct MapLeaf: Equatable, Sendable {
    /// The group of leafs this one is seen with, for ``MapVisibility``, or −1 when nothing can be in it.
    public let cluster: Int

    /// The area this leaf is in, below 256, or −1 for none.
    ///
    /// Closed doors divide areas from each other.
    public let area: Int

    /// The box round the leaf, in world units.
    public let bounds: Bounds

    /// The leaf's entries in ``BSPFile/leafSurfaces``.
    public let surfaces: Range<Int>

    /// The first of the leaf's surfaces as the file stores it, which for a leaf without surfaces may be any
    /// number; the renderer keeps it as id's tree does (`R_LoadNodesAndLeafs`, `tr_bsp.c`).
    public let surfaceStart: Int

    /// The leaf's entries in ``BSPFile/leafBrushes``.
    public let brushes: Range<Int>

    /// Reads a leaf from its lump.
    ///
    /// A cluster that the visibility lump doesn't have is allowed: id takes it as seeing everything.
    ///
    /// - Parameters:
    ///   - reader: The reader at the record, which is consumed.
    ///   - directory: The file's directory, for checking indexes.
    /// - Throws: `MalformedDataError` when an index or the area is bad.
    init(reading reader: inout BinaryReader, in directory: BSPDirectory) throws(MalformedDataError) {
        cluster = Int(try reader.read(Int32.self))
        let start = reader
        area = Int(try reader.read(Int32.self))
        guard (-1..<BSPFile.maximumAreaCount).contains(area) else {
            throw start.malformed("area \(area), not below \(BSPFile.maximumAreaCount)")
        }
        bounds = try reader.readWholeBounds()
        var startReader = reader
        surfaceStart = Int((try? startReader.read(Int32.self)) ?? 0)
        surfaces = try directory.range(in: .leafSurfaces, from: &reader)
        brushes = try directory.range(in: .leafBrushes, from: &reader)
    }
}

/// The world, or a part of it that moves as one (`dmodel_t`, `qfiles.h`).
///
/// Model 0 is the world. An entity whose `model` is `*3` is model 3, such as a door or a lift.
///
/// ```swift
/// let world = map.models[0]
/// let drawn = map.surfaces[world.surfaces]
/// ```
public struct MapModel: Equatable, Sendable {
    /// The box round the model where the map has it, in world units.
    public let bounds: Bounds

    /// The model's surfaces in ``BSPFile/surfaces``.
    public let surfaces: Range<Int>

    /// The first of the model's surfaces as the file stores it, which for a model without surfaces may be any
    /// number; the renderer keeps it as id's brush models do (`R_LoadSubmodels`, `tr_bsp.c`).
    public let surfaceStart: Int

    /// The model's brushes in ``BSPFile/brushes``.
    public let brushes: Range<Int>

    /// Reads a model from its lump.
    ///
    /// - Parameters:
    ///   - reader: The reader at the record, which is consumed.
    ///   - directory: The file's directory, for checking indexes.
    /// - Throws: `MalformedDataError` when an index is bad.
    init(reading reader: inout BinaryReader, in directory: BSPDirectory) throws(MalformedDataError) {
        bounds = try reader.readBounds()
        var startReader = reader
        surfaceStart = Int((try? startReader.read(Int32.self)) ?? 0)
        surfaces = try directory.range(in: .surfaces, from: &reader)
        brushes = try directory.range(in: .brushes, from: &reader)
    }
}
