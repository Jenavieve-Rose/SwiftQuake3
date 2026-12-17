// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_sample.c (`AAS_BoxOnPlaneSide2`, `AAS_AASLinkEntity`, `AAS_LinkEntityClientBBox`,
// `AAS_BBoxAreas`, `AAS_AllocAASLink`'s message)

public import Quake3Foundation

extension AASWorld {
    /// The most nodes the linking keeps waiting to be tested (`linkstack[128]`, checked at 127).
    private static let linkStackCapacity = 127

    /// Returns the sides of a plane a box is on: 1 for in front, 2 for behind, 3 for both (`AAS_BoxOnPlaneSide2`).
    ///
    /// - Parameters:
    ///   - mins: The box's lower corner.
    ///   - maxs: The box's upper corner.
    ///   - plane: The plane.
    /// - Returns: The sides.
    static func sides(ofBox mins: Vector3, _ maxs: Vector3, plane: AASPlane) -> Int {
        var nearest = Vector3.zero
        var farthest = Vector3.zero
        for axis in 0..<3 {
            nearest[axis] = plane.normal[axis] < 0 ? mins[axis] : maxs[axis]
            farthest[axis] = plane.normal[axis] < 0 ? maxs[axis] : mins[axis]
        }
        let first = plane.normal.dot(nearest) - plane.distance
        let second = plane.normal.dot(farthest) - plane.distance
        return (first >= 0 ? 1 : 0) | (second < 0 ? 2 : 0)
    }

    /// Links an entity into every area a box touches, and returns the first link of its list of areas
    /// (`AAS_AASLinkEntity`).
    ///
    /// The box goes down the tree to each side of each node's plane it is on. An area the entity is already linked
    /// into is passed over; each new link goes first in the entity's list and first in the area's. When the heap
    /// runs out the links so far are kept, with a fatal message if the library is a developer's.
    ///
    /// - Parameters:
    ///   - mins: The box's lower corner, in the world.
    ///   - maxs: The box's upper corner, in the world.
    ///   - entity: The entity's number.
    ///   - engine: Where errors are printed.
    /// - Returns: The first link of the entity's list of areas, or `nil` for none.
    mutating func link(boxMins mins: Vector3, maxs: Vector3, entity: Int32, engine: some BotLibraryImport) -> Int? {
        guard isLoaded else {
            engine.print(.error, "AAS_LinkEntity: aas not loaded\n")
            return nil
        }
        var areas: Int?
        var stack: [Int32] = [1]
        while let node = stack.popLast() {
            if node < 0 {
                let area = Int(-node)
                if isLinked(entity, inArea: area) { continue }
                guard let link = links.allocate() else {
                    if isDeveloper { engine.print(.fatal, "empty aas link heap\n") }
                    return areas
                }
                links[link] = AASLinkHeap.Link(
                    entity: entity, area: -node, previousEntity: nil,
                    nextEntity: links.areaHeads[area], previousArea: nil, nextArea: areas)
                if let first = areas { links[first].previousArea = link }
                areas = link
                if let first = links.areaHeads[area] { links[first].previousEntity = link }
                links.areaHeads[area] = link
                continue
            }
            if node == 0 { continue }
            let entry = file.nodes[Int(node)]
            let side = Self.sides(ofBox: mins, maxs, plane: file.planes[Int(entry.plane)])
            if side & 1 != 0 { stack.append(entry.front) }
            if stack.count >= Self.linkStackCapacity { return linkOverflow(areas, engine) }
            if side & 2 != 0 { stack.append(entry.back) }
            if stack.count >= Self.linkStackCapacity { return linkOverflow(areas, engine) }
        }
        return areas
    }

    /// Returns `true` if an entity has a link in an area's list; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - area: The area's number.
    /// - Returns: Whether the entity is linked there.
    private func isLinked(_ entity: Int32, inArea area: Int) -> Bool {
        var link = links.areaHeads[area]
        while let current = link {
            if links[current].entity == entity { return true }
            link = links[current].nextEntity
        }
        return false
    }

    /// Prints that the linking's nodes overflowed and gives the links so far.
    ///
    /// - Parameters:
    ///   - areas: The first link of the entity's list so far.
    ///   - engine: Where the error is printed.
    /// - Returns: `areas`.
    private func linkOverflow(_ areas: Int?, _ engine: some BotLibraryImport) -> Int? {
        engine.print(.error, "AAS_LinkEntity: stack overflow\n")
        return areas
    }

    /// Links an entity into every area a standing player's box could be in while touching the entity's box
    /// (`AAS_LinkEntityClientBBox`).
    ///
    /// The entity's box grows by the player's box: its lower corner less the player's upper corner, its upper
    /// corner less the player's lower corner.
    ///
    /// - Parameters:
    ///   - mins: The entity's lower corner, in the world.
    ///   - maxs: The entity's upper corner, in the world.
    ///   - entity: The entity's number.
    ///   - presence: The player's way of being present.
    ///   - engine: Where errors are printed.
    /// - Returns: The first link of the entity's list of areas, or `nil` for none.
    mutating func linkClientBox(
        mins: Vector3, maxs: Vector3, entity: Int32, presence: AASPresence, engine: some BotLibraryImport
    ) -> Int? {
        let box = presenceBoundingBox(presence, engine: engine)
        return link(boxMins: mins - box.maxs, maxs: maxs - box.mins, entity: entity, engine: engine)
    }

    /// Returns the areas a box touches, in the order the linking finds them (`AAS_BBoxAreas`).
    ///
    /// The box is linked as entity -1 and unlinked again.
    ///
    /// ```swift
    /// let areas = world.boxAreas(mins: origin - 64, maxs: origin + 64, maximum: 128, engine: engine)
    /// ```
    ///
    /// - Parameters:
    ///   - mins: The box's lower corner, in the world.
    ///   - maxs: The box's upper corner, in the world.
    ///   - maximum: The most areas wanted.
    ///   - engine: Where errors are printed.
    /// - Returns: The areas' numbers.
    public mutating func boxAreas(mins: Vector3, maxs: Vector3, maximum: Int, engine: some BotLibraryImport)
        -> [Int32]
    {
        let first = link(boxMins: mins, maxs: maxs, entity: -1, engine: engine)
        var areas: [Int32] = []
        var link = first
        while let current = link, areas.count < maximum {
            areas.append(links[current].area)
            link = links[current].nextArea
        }
        links.unlink(from: first)
        return areas
    }

    /// Returns the areas an entity is linked into, the most recent first.
    ///
    /// - Parameter entity: The entity's number.
    /// - Returns: The areas' numbers, none for a number out of range.
    public func linkedAreas(ofEntity entity: Int32) -> [Int32] {
        guard entities.indices.contains(Int(entity)) else { return [] }
        var areas: [Int32] = []
        var link = entities[Int(entity)].firstAreaLink
        while let current = link {
            areas.append(links[current].area)
            link = links[current].nextArea
        }
        return areas
    }

    /// Returns the entities linked into an area, the most recent first (`arealinkedentities`).
    ///
    /// - Parameter area: The area's number.
    /// - Returns: The entities' numbers, none for a number out of range.
    public func linkedEntities(inArea area: Int32) -> [Int32] {
        guard links.areaHeads.indices.contains(Int(area)) else { return [] }
        var entities: [Int32] = []
        var link = links.areaHeads[Int(area)]
        while let current = link {
            entities.append(links[current].entity)
            link = links[current].nextEntity
        }
        return entities
    }

    /// The number of links not in use (`numaaslinks`).
    public var freeLinkCount: Int { links.freeCount }
}
