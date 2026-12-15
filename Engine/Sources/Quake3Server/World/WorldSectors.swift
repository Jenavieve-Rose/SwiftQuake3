// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A tree of upright slabs that keeps entities near the ones they could touch (`worldSector_t`, `sv_world.c`).
///
/// The world is halved four times across its longer side. An entity is in the smallest part that holds all of it, so
/// looking in a box passes over most of the others. Height doesn't count.
///
/// ```swift
/// var sectors = WorldSectors(world: map.bounds(of: .world))
/// let sector = sectors.insert(64, in: doorBounds)
/// ```
struct WorldSectors: Sendable {
    /// A part of the world.
    private struct Sector: Sendable {
        /// The coordinate that divides it, 0 for x and 1 for y.
        var axis = 0

        /// Where it is divided.
        var distance: Float = 0

        /// The parts above and below ``distance``, or `nil` when it isn't divided.
        var children: (above: Int, below: Int)?

        /// The entities in it and in none of its parts, the newest last.
        var entities: [Int] = []
    }

    /// How often the world is halved (`AREA_DEPTH`).
    private static let depth = 4

    /// The parts, the whole world first.
    private var sectors: [Sector] = []

    /// Creates a tree without entities (`SV_ClearWorld`).
    ///
    /// - Parameter world: The box round the map.
    init(world: Bounds) {
        _ = divide(world, depth: 0)
    }

    /// Adds a part and the parts of it (`SV_CreateworldSector`).
    ///
    /// - Parameters:
    ///   - bounds: The part.
    ///   - depth: How often the world was halved to get it.
    /// - Returns: The part's index.
    private mutating func divide(_ bounds: Bounds, depth: Int) -> Int {
        let index = sectors.count
        sectors.append(Sector())
        guard depth < Self.depth else { return index }
        let size = bounds.maximum - bounds.minimum
        let axis = size.x > size.y ? 0 : 1
        let distance = 0.5 * (bounds.maximum[axis] + bounds.minimum[axis])
        var above = bounds
        var below = bounds
        above.minimum[axis] = distance
        below.maximum[axis] = distance
        sectors[index].axis = axis
        sectors[index].distance = distance
        let first = divide(above, depth: depth + 1)
        sectors[index].children = (first, divide(below, depth: depth + 1))
        return index
    }

    /// The number of entities in each part, the whole world first, for `sectorlist`.
    var entityCounts: [Int] { sectors.map(\.entities.count) }

    /// Adds an entity to the smallest part that holds all of it.
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - box: The space it takes up.
    /// - Returns: The part's index, which ``remove(_:from:)`` needs.
    mutating func insert(_ entity: Int, in box: Bounds) -> Int {
        var index = 0
        while let children = sectors[index].children {
            if box.minimum[sectors[index].axis] > sectors[index].distance {
                index = children.above
            } else if box.maximum[sectors[index].axis] < sectors[index].distance {
                index = children.below
            } else {
                break
            }
        }
        sectors[index].entities.append(entity)
        return index
    }

    /// Takes an entity out of its part.
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - index: The part it is in, from ``insert(_:in:)``.
    mutating func remove(_ entity: Int, from index: Int) {
        sectors[index].entities.removeAll { $0 == entity }
    }

    /// Lists the entities in a box (`SV_AreaEntities`).
    ///
    /// The order is id's, which the game module can see: the larger parts first, and in each the newest first.
    ///
    /// - Parameters:
    ///   - box: The box. Entities that only touch it count.
    ///   - limit: The most entities to list.
    ///   - bounds: Gives the space that an entity takes up.
    /// - Returns: The entities' numbers, and how many parts had more when the list was full.
    /// - Throws: What `bounds` throws.
    func entities<Failure: Error>(
        in box: Bounds, limit: Int, bounds: (Int) throws(Failure) -> Bounds
    ) throws(Failure) -> (numbers: [Int], overflowCount: Int) {
        var found: [Int] = []
        var overflowCount = 0
        var waiting = [0]
        search: while let index = waiting.popLast() {
            let sector = sectors[index]
            for entity in sector.entities.reversed() where box.touches(try bounds(entity)) {
                guard found.count < limit else {
                    // id leaves this part and what is in it, and goes on with the others.
                    overflowCount += 1
                    continue search
                }
                found.append(entity)
            }
            guard let children = sector.children else { continue }
            if box.minimum[sector.axis] < sector.distance { waiting.append(children.below) }
            if box.maximum[sector.axis] > sector.distance { waiting.append(children.above) }
        }
        return (found, overflowCount)
    }
}

extension Bounds {
    /// Returns whether two boxes have a point in common, if only on their surfaces.
    ///
    /// - Parameter other: The other box.
    /// - Returns: `true` if they do; otherwise, `false`.
    fileprivate func touches(_ other: Bounds) -> Bool {
        !any(other.minimum .> maximum) && !any(other.maximum .< minimum)
    }
}
