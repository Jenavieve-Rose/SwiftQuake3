// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_sample.c (`AAS_AreaEntityCollision`), botlib/be_aas_bspq3.c (`AAS_EntityCollision`)

public import Quake3Foundation

extension AASWorld {
    /// Returns where a player's box hits the entities linked into an area, if it hits one
    /// (`AAS_AreaEntityCollision`).
    ///
    /// - Parameters:
    ///   - area: The area.
    ///   - start: Where the box starts.
    ///   - end: Where it would end.
    ///   - presence: The way of being present, which gives the box.
    ///   - passEntity: The entity to ignore.
    ///   - engine: What traces the box against each entity.
    /// - Returns: The trace of the nearest hit, its area and plane 0, or `nil` when the box hits none.
    func areaEntityCollision(
        _ area: Int32, from start: Vector3, to end: Vector3, presence: AASPresence, passEntity: Int32,
        engine: some BotLibraryImport
    ) -> AASTrace? {
        let box = presenceBoundingBox(presence, engine: engine)
        var nearest = BotTrace(
            allSolid: false, startSolid: false, fraction: 1, endPosition: .zero,
            plane: Plane(normal: .zero, distance: 0), surfaceFlags: 0, entity: 0)
        var didHit = false
        var link = links.areaHeads[Int(area)]
        while let current = link {
            let entity = links[current].entity
            link = links[current].nextEntity
            guard entity != passEntity else { continue }
            if entityCollision(
                entity, from: start, mins: box.mins, maxs: box.maxs, to: end,
                contentMask: Self.solidOrPlayerClip, trace: &nearest, engine: engine)
            {
                didHit = true
            }
        }
        guard didHit else { return nil }
        return AASTrace(startsInSolid: nearest.startSolid, endPosition: nearest.endPosition, entity: nearest.entity)
    }

    /// The contents a player's box stops at among entities (`CONTENTS_SOLID|CONTENTS_PLAYERCLIP`).
    static let solidOrPlayerClip: Int32 = 0x1 | 0x10000

    /// Traces a box against one entity, keeping the result when it is nearer than the trace so far
    /// (`AAS_EntityCollision`, `be_aas_bspq3.c`).
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - start: Where the box starts.
    ///   - mins: The box's lower corner.
    ///   - maxs: The box's upper corner.
    ///   - end: Where it would end.
    ///   - contentMask: The contents that stop it.
    ///   - trace: The nearest hit so far, replaced by a nearer one.
    ///   - engine: What traces the box (`EntityTrace`).
    /// - Returns: `true` if the entity was hit nearer than `trace`; otherwise, `false`.
    public func entityCollision(
        _ entity: Int32, from start: Vector3, mins: Vector3, maxs: Vector3, to end: Vector3, contentMask: Int32,
        trace: inout BotTrace, engine: some BotLibraryImport
    ) -> Bool {
        let result = engine.entityTrace(
            from: start, mins: mins, maxs: maxs, to: end, entity: entity,
            contentMask: contentMask)
        guard result.fraction < trace.fraction else { return false }
        trace = result
        return true
    }
}
