// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_Reachability_Grapple`, `AAS_Reachability_WeaponJump`)

import Foundation
import Quake3Foundation

extension AASWorld {
    /// The sky surface flag a grapple can't hold to (`SURF_SKY`, `surfaceflags.h`).
    static let skySurface: Int32 = 4

    /// The smallest slope a grapple pulls up at: the tangent of 15 degrees, as id's code computed it.
    static let grappleSlope = tan(2 * Double.pi * 15 / 360)

    /// Returns where a player standing in an area is: its centre dropped 1,000 units as a crouching player, or
    /// `nil` when that starts in solid.
    ///
    /// - Parameters:
    ///   - area: The area.
    ///   - engine: What the drop is traced through.
    /// - Returns: The point.
    private func standingPoint(in area: Int32, engine: some BotLibraryImport) -> Vector3? {
        let centre = file.areas[Int(area)].center
        var end = centre
        end.z -= 1000
        let trace = traceClientBox(from: centre, to: end, presence: .crouch, passEntity: -1, engine: engine)
        return trace.startsInSolid ? nil : trace.endPosition
    }

    /// Makes the grapple hook pulls from a grounded area a standing player fits in to the walls and ceilings of a
    /// higher area (`AAS_Reachability_Grapple`).
    ///
    /// A solid face of the second area that faces the player, is at least 64 units above it, faces sideways or
    /// down, and is at most 2,000 units away across and at least 15 degrees up, gives a pull when the world wall
    /// behind it, within 32 units and not sky, can be reached in a straight line to within 24 units of the face's
    /// centre, and a player dropped from there lands, before falling far enough to be hurt, in a grounded area
    /// without slime or lava that isn't the first and has no reachability from it yet, with no cluster portal on the
    /// way. The pull costs `rs_startgrapple` plus a quarter of its length. id's code never makes them from liquid
    /// areas.
    ///
    /// - Parameters:
    ///   - area: The area the pull starts in.
    ///   - other: The area whose faces it pulls to.
    ///   - engine: Where a full heap is reported, and what the pulls are traced through.
    mutating func makeGrappleReachability(from area: Int32, to other: Int32, engine: some BotLibraryImport) {
        guard isGroundedArea(area), file.areaSettings[Int(area)].presence.contains(.normal), !isSwimArea(area),
            file.areas[Int(other)].maxs.z >= file.areas[Int(area)].mins.z,
            let start = standingPoint(in: area, engine: engine)
        else { return }
        for signed in signedFaces(ofArea: other) {
            let face = file.faces[Int(abs(signed))]
            guard face.flags.contains(.solid) else { continue }
            let normal = file.planes[Int(face.plane)].normal
            let corner = file.vertexes[Int(file.edges[Int(abs(file.edgeIndex[Int(face.firstEdge)]))].start)]
            if normal.dot(corner - start) > 0 { continue }
            let centre = centre(ofFace: abs(signed))
            if centre.z < start.z + 64 { continue }
            if normal.dot(Vector3(0, 0, -1)) < 0 { continue }
            var across = centre - start
            let rise = across.z
            across.z = 0
            let distance = across.length
            if distance == 0 || distance > 2000 { continue }
            if Double(rise / distance) < Self.grappleSlope { continue }
            let wall = engine.trace(
                from: centre, mins: .zero, maxs: .zero, to: centre + normal * -500, passEntity: 0,
                contentMask: Self.solidContents)
            if wall.surfaceFlags & Self.skySurface != 0 || wall.fraction * 500 > 32 { continue }
            var direction = centre - start
            direction.normalize()
            let reach = traceClientBox(
                from: start + direction * 4, to: wall.endPosition, presence: .normal, passEntity: -1, engine: engine)
            if (reach.endPosition - centre).length > 24 { continue }
            var bottom = reach.endPosition
            bottom.z -= Float(fallDamageDistance())
            let drop = traceClientBox(
                from: reach.endPosition, to: bottom, presence: .normal, passEntity: -1, engine: engine)
            if drop.fraction >= 1 { continue }
            let landing = areaNumber(at: drop.endPosition, engine: engine)
            guard !isSlimeArea(landing), !isLavaArea(landing), landing != area,
                !construction.hasReachability(from: area, to: landing), isGroundedArea(landing)
            else { continue }
            let crossed = traceAreas(from: start, to: wall.endPosition, maximum: 20, engine: engine)
            if crossed.count >= 20 || crossed.contains(where: { isClusterPortalArea($0.area) }) { continue }
            let length = (wall.endPosition - start).length
            let reachability = AASReachability(
                area: landing, face: signed, edge: 0, start: start, end: wall.endPosition,
                travelType: AASTravel.grappleHook.rawValue,
                travelTime: Self.travelTime(Double(settings.startGrappleTime) + Double(length) * 0.25))
            if !addReachability(reachability, from: area, engine: engine) { return }
        }
    }

    /// Makes a rocket jump from a grounded area without liquid to a ground face of a higher grounded area marked
    /// for weapon jumps; returns `true` if it did (`AAS_Reachability_WeaponJump`).
    ///
    /// From the first area's standing point, each ground face whose centre is at least 64 units higher is tried:
    /// with the rocket jump's upward speed it must need less than 300 units a second across, and a jump steered
    /// that way must land in the area or on a jump pad within 30 frames, without damage, slime or lava. id's code
    /// could also make BFG jumps but had them turned off.
    ///
    /// - Parameters:
    ///   - area: The area the jump starts in.
    ///   - other: The area it lands in.
    ///   - engine: Where a full heap is reported, and what the jump is predicted through.
    /// - Returns: Whether a reachability was made.
    mutating func makeWeaponJumpReachability(from area: Int32, to other: Int32, engine: some BotLibraryImport) -> Bool {
        guard isGroundedArea(area), !isSwimArea(area), isGroundedArea(other),
            file.areaSettings[Int(other)].flags.contains(.weaponJump),
            file.areas[Int(other)].maxs.z >= file.areas[Int(area)].mins.z,
            let start = standingPoint(in: area, engine: engine)
        else { return false }
        for signed in signedFaces(ofArea: other) {
            guard file.faces[Int(abs(signed))].flags.contains(.ground) else { continue }
            let centre = centre(ofFace: abs(signed))
            if centre.z < start.z + 64 { continue }
            let upward = rocketJumpZVelocity(start, engine: engine)
            let needed = horizontalVelocityForJump(upward, from: start, to: centre)
            guard needed.isPossible, needed.velocity < 300 else { continue }
            var direction = centre - start
            direction.z = 0
            direction.normalize()
            let move =
                predictClientMovement(
                    entity: -1, origin: start, presence: .normal, isOnGround: true, velocity: Vector3(0, 0, upward),
                    commandMove: direction * needed.velocity, commandFrames: 30, maximumFrames: 30, frameTime: 0.1,
                    stopEvents: [
                        .enterWater, .enterSlime, .enterLava, .hitGroundDamage, .touchJumpPad, .hitGround,
                        .hitGroundArea,
                    ], stopArea: other, visualize: false, engine: engine) ?? AASClientMove()
            guard move.frames < 30, move.stopEvent.isDisjoint(with: [.enterSlime, .enterLava, .hitGroundDamage]),
                !move.stopEvent.isDisjoint(with: [.hitGroundArea, .touchJumpPad])
            else { continue }
            let reachability = AASReachability(
                area: other, face: 0, edge: 0, start: start, end: centre, travelType: AASTravel.rocketJump.rawValue,
                travelTime: Self.travelTime(settings.rocketJumpTime))
            return addReachability(reachability, from: area, engine: engine)
        }
        return false
    }
}
