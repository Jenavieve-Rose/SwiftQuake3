// SPDX-License-Identifier: GPL-2.0-or-later

/// The order in which a view draws its surfaces: material first, then entity, fog and dynamic light.
///
/// id packs these four into one `int` and sorts the integers (`R_AddDrawSurf`, `tr_main.c`). The port keeps the
/// packed value, because its order is the order the back end draws in, and reads the parts back by name:
///
/// - bits 17 and up: the material's ``Material/sortedIndex``;
/// - bits 7 to 16: the entity, ``SortKey/worldEntity`` for the world and polygons;
/// - bits 2 to 6: the fog volume, 0 for none;
/// - bits 0 and 1: whether a dynamic light touches the surface.
///
/// Keys compare as the unsigned integers id sorts.
///
/// ```swift
/// let key = SortKey(sortedIndex: material.sortedIndex, entity: SortKey.worldEntity, fog: 0, dynamicLight: 0)
/// key.entity  // 1022
/// ```
public struct SortKey: Comparable, Hashable, Sendable {
    /// The shift of the material's sorted index (`QSORT_SHADERNUM_SHIFT`).
    public static let materialShift: UInt32 = 17

    /// The shift of the entity number (`QSORT_ENTITYNUM_SHIFT`).
    public static let entityShift: UInt32 = 7

    /// The shift of the fog number (`QSORT_FOGNUM_SHIFT`).
    public static let fogShift: UInt32 = 2

    /// The entity number of the world, and of polygons added to a scene (`ENTITYNUM_WORLD`).
    public static let worldEntity = 1022

    /// The packed key, as id's `drawSurf_t.sort` holds it.
    public let packed: UInt32

    /// Creates a key from its parts, combined with a bitwise or as id does.
    ///
    /// - Parameters:
    ///   - sortedIndex: The material's place in the sorted list of materials.
    ///   - entity: The entity's number in the scene, or ``worldEntity``.
    ///   - fog: The fog volume, 0 for none.
    ///   - dynamicLight: 1 when a dynamic light touches the surface; otherwise, 0.
    public init(sortedIndex: Int, entity: Int, fog: Int, dynamicLight: Int) {
        packed =
            UInt32(truncatingIfNeeded: sortedIndex) << Self.materialShift
            | UInt32(truncatingIfNeeded: entity) << Self.entityShift
            | UInt32(truncatingIfNeeded: fog) << Self.fogShift
            | UInt32(truncatingIfNeeded: dynamicLight)
    }

    /// The material's sorted index (`R_DecomposeSort`, which masks it to `MAX_SHADERS`).
    public var sortedIndex: Int { Int(packed >> Self.materialShift & 16_383) }

    /// The entity number.
    public var entity: Int { Int(packed >> Self.entityShift & 1023) }

    /// The fog volume, 0 for none.
    public var fog: Int { Int(packed >> Self.fogShift & 31) }

    /// The dynamic-light bits: 1 when a light touches the surface.
    public var dynamicLight: Int { Int(packed & 3) }

    /// Returns `true` if `lhs` sorts before `rhs`: by material, then entity, fog and light flag; otherwise,
    /// `false`.
    ///
    /// - Parameters:
    ///   - lhs: One key.
    ///   - rhs: The other.
    /// - Returns: Whether `lhs` packs to a smaller number.
    public static func < (lhs: SortKey, rhs: SortKey) -> Bool { lhs.packed < rhs.packed }
}

/// What a draw surface draws.
///
/// id's draw surface points at the surface's data; the port names it by number instead.
public enum DrawSource: Equatable, Sendable {
    /// A surface of the world or of a brush model, by its index in ``RenderWorld/surfaces``.
    case world(Int)

    /// An entity drawn whole: a sprite, beam or rail, or a model id cannot draw, by its index in the scene.
    case entity(Int)

    /// A polygon added to the scene, by its index among the frame's polygons.
    case polygon(Int)

    /// A surface of a mesh model, drawn for the entity its key names: the model's handle, the level of detail and
    /// the surface's index in that level.
    case mesh(model: Int, level: Int, surface: Int)
}

/// One thing a view draws, with the key that orders it (`drawSurf_t`, `tr_local.h`).
///
/// The front end makes these while it walks the world and the scene, and sorts them by ``key`` with id's own
/// quicksort (``DrawSorting``), whose order for equal keys the back end's batching depends on.
///
/// ```swift
/// let surface = DrawSurface(key: key, source: .world(12))
/// ```
public struct DrawSurface: Equatable, Sendable {
    /// The sort key.
    public var key: SortKey

    /// The surface, entity or polygon drawn.
    public var source: DrawSource

    /// The dynamic lights that may reach a world or brush-model surface, one bit for each in the view's order
    /// (`dlightBits`, kept on the surface in id); 0 for everything else.
    ///
    /// The key's light flag says only whether any bit is set; the back end projects each light set here.
    public var lightBits: UInt32

    /// Creates a draw surface.
    ///
    /// - Parameters:
    ///   - key: The sort key.
    ///   - source: What it draws.
    ///   - lightBits: The lights that may reach it, a bit each.
    public init(key: SortKey, source: DrawSource, lightBits: UInt32 = 0) {
        self.key = key
        self.source = source
        self.lightBits = lightBits
    }
}
