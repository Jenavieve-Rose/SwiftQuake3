// SPDX-License-Identifier: GPL-2.0-or-later

/// A section of a map file, in the order the file's header lists them (`LUMP_*`, `qfiles.h`).
///
/// A map file starts with `IBSP`, a version and a directory of seventeen lumps, each an offset and a length.
/// The raw value is the lump's position in that directory. Every lump but the entity text is an array of
/// records of ``recordSize`` bytes. ``BSPDirectory`` reads the directory and opens the lumps.
public enum BSPLump: Int, CaseIterable, Sendable {
    /// The entities as text, one `{ "key" "value" … }` block for each, the world first.
    case entities

    /// The names of the materials, with the surface and contents flags the map compiler gave them.
    case materials

    /// The planes that nodes and brush sides refer to.
    case planes

    /// The inner nodes of the tree that divides the world.
    case nodes

    /// The leafs of the tree, each an empty or solid region.
    case leafs

    /// The surfaces each leaf touches, as indexes into ``surfaces``.
    case leafSurfaces

    /// The brushes each leaf touches, as indexes into ``brushes``.
    case leafBrushes

    /// The world, then each part of it that can move, such as doors and lifts.
    case models

    /// The convex solids that things collide with.
    case brushes

    /// The sides of the brushes.
    case brushSides

    /// The vertices of the surfaces and the control points of the curved ones.
    case vertices

    /// The corners of the surfaces' triangles, each counted from its surface's first vertex.
    case indexes

    /// The brushes filled with fog.
    case fogs

    /// What is drawn: flat faces, curved patches, triangle models and flares.
    case surfaces

    /// The lightmaps, 128 pixels square with three bytes to a pixel.
    case lightmaps

    /// The light in the air at regular points, for lighting things that move.
    case lightGrid

    /// Which groups of leafs can see each other.
    case visibility

    /// The size of the file's header in bytes: the identifier, the version, and an offset and length per lump.
    static let headerSize = 8 + allCases.count * 8

    /// The size of one of the lump's records in bytes, and 1 for the two that are not arrays of records.
    ///
    /// The remainder of a lightmap lump is ignored, as id does; every other lump must divide evenly.
    var recordSize: Int {
        switch self {
        case .entities, .visibility: 1
        case .materials: 72
        case .planes: 16
        case .nodes: 36
        case .leafs: 48
        case .leafSurfaces, .leafBrushes, .indexes: 4
        case .models: 40
        case .brushes: 12
        case .brushSides: 8
        case .vertices: 44
        case .fogs: 72
        case .surfaces: 104
        case .lightmaps: Lightmap.byteCount
        case .lightGrid: 8
        }
    }

    /// The lump's name in error messages.
    var name: String {
        switch self {
        case .leafSurfaces: "leaf surfaces"
        case .leafBrushes: "leaf brushes"
        case .brushSides: "brush sides"
        case .lightGrid: "light grid"
        default: "\(self)"
        }
    }
}
