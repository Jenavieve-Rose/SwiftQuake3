// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_Reachability_JumpPad`)

import Quake3Foundation

extension AASWorld {
    /// Makes the jump pad flights: from every jump pad area a `trigger_push` brush touches to where its push lands,
    /// and, for pads that push almost straight up, to the floors a bot can steer to in the air
    /// (`AAS_Reachability_JumpPad`).
    ///
    /// The push (``jumpPadPush(_:engine:)``) is printed. A push with a horizontal part is predicted until the player
    /// leaves the pad's areas, at most 20 times; the area it lands in is reached from each of the pad's areas. When
    /// neither horizontal part is more than 100 units a second, each ground face of every other area that is no
    /// lower than the start and needs less than 150 units a second across at the push's upward speed is tried with
    /// that steering for 30 frames: one that lands in the area, a jump pad or a teleporter, without damage, slime
    /// or lava, outside the pad's areas, gives a flight. A flight's face is the upward speed and its edge the speed
    /// across. As id's code did, a pad that pushes too fast sideways for steering leaves its brush linked as
    /// entity -1.
    ///
    /// - Parameter engine: Where messages are printed, what gives the brushes' bounds, and what the flights are
    ///   predicted through.
    mutating func makeJumpPadReachabilities(engine: some BotLibraryImport) {
        var entity = bspEntities.next(after: 0)
        while entity != 0 {
            defer { entity = bspEntities.next(after: entity) }
            guard className(ofEntity: entity, engine: engine) == "trigger_push",
                let pad = jumpPadPush(entity, engine: engine)
            else { continue }
            let first = linkClientBox(mins: pad.mins, maxs: pad.maxs, entity: -1, presence: .crouch, engine: engine)
            var areas: [Int32] = []
            var link = first
            while let current = link {
                areas.append(links[current].area)
                link = links[current].nextArea
            }
            guard areas.contains(where: { isJumpPadArea($0) }) else {
                engine.print(.message, "trigger_push not in any jump pad area\n")
                links.unlink(from: first)
                continue
            }
            let shown = [pad.velocity.x, pad.velocity.y, pad.velocity.z]
                .map { Double($0).fixedPointText(fractionDigits: 6) }.joined(separator: " ")
            engine.print(.message, "found a trigger_push with velocity \(shown)\n")
            let type = AASTravel.jumpPad.rawValue | teamTravelFlags(ofEntity: entity, engine: engine)
            var start = pad.start
            var velocity = pad.velocity
            if velocity.x != 0 || velocity.y != 0 {
                guard makePushFlights(areas, type, &start, &velocity, engine: engine) else {
                    links.unlink(from: first)
                    return
                }
            }
            if abs(velocity.x) > 100 || abs(velocity.y) > 100 { continue }
            guard makeSteeredFlights(areas, type, start, velocity, engine: engine) else {
                links.unlink(from: first)
                return
            }
            links.unlink(from: first)
        }
    }

    /// Makes the flights of a push without steering, from each of the pad's areas to where the push lands; returns
    /// `false` when id's heap ran out.
    ///
    /// - Parameters:
    ///   - areas: The areas the pad's brush touches.
    ///   - type: The travel type with the pad's team flags.
    ///   - start: Where the push starts, moved to where the last prediction inside the pad ended.
    ///   - velocity: The push, changed to the velocity there.
    ///   - engine: Where a full heap is reported, and what the flight is predicted through.
    /// - Returns: `true` unless the heap ran out.
    private mutating func makePushFlights(
        _ areas: [Int32], _ type: Int32, _ start: inout Vector3, _ velocity: inout Vector3,
        engine: some BotLibraryImport
    ) -> Bool {
        var move = AASClientMove()
        var landing: Int32 = 0
        var tries = 0
        while tries < 20 {
            move =
                predictClientMovement(
                    entity: -1, origin: start, presence: .normal, isOnGround: false, velocity: velocity,
                    commandMove: .zero, commandFrames: 0, maximumFrames: 30, frameTime: 0.1,
                    stopEvents: [
                        .hitGround, .enterWater, .enterSlime, .enterLava, .hitGroundDamage, .touchJumpPad,
                        .touchTeleporter,
                    ], stopArea: 0, visualize: routingVariables.visualizeJumpPads, engine: engine) ?? AASClientMove()
            landing = move.endArea
            if !areas.contains(where: { isJumpPadArea($0) && $0 == landing }) { break }
            start = move.endPosition
            velocity = move.velocity
            tries += 1
        }
        guard landing != 0, tries < 20 else { return true }
        let across = Self.truncatedInt32(Double(velocity.x * velocity.x + velocity.y * velocity.y).squareRoot())
        for area in areas where isJumpPadArea(area) {
            if construction.hasReachability(from: area, to: landing) { continue }
            let reachability = AASReachability(
                area: landing, face: Self.truncatedInt32(velocity.z), edge: across, start: start,
                end: move.endPosition, travelType: type, travelTime: Self.travelTime(settings.jumpPadTime))
            if !addReachability(reachability, from: area, engine: engine) { return false }
        }
        return true
    }

    /// Makes the steered flights of a push to the floors of other areas; returns `false` when id's heap ran out.
    ///
    /// - Parameters:
    ///   - areas: The areas the pad's brush touches.
    ///   - type: The travel type with the pad's team flags.
    ///   - start: Where the push starts.
    ///   - velocity: The push.
    ///   - engine: Where a full heap is reported, and what the flights are predicted through.
    /// - Returns: `true` unless the heap ran out.
    private mutating func makeSteeredFlights(
        _ areas: [Int32], _ type: Int32, _ start: Vector3, _ velocity: Vector3, engine: some BotLibraryImport
    ) -> Bool {
        for other in Int32(1)..<Int32(max(1, file.areas.count)) {
            if areas.contains(where: {
                construction.hasReachability(from: $0, to: other) || (isJumpPadArea($0) && $0 == other)
            }) {
                continue
            }
            for signed in signedFaces(ofArea: other) {
                guard file.faces[Int(abs(signed))].flags.contains(.ground) else { continue }
                let centre = centre(ofFace: abs(signed))
                if centre.z < start.z { continue }
                let needed = horizontalVelocityForJump(velocity.z, from: start, to: centre)
                guard needed.isPossible, needed.velocity < 150 else { continue }
                var direction = centre - start
                direction.z = 0
                direction.normalize()
                let steering = direction * needed.velocity
                let move =
                    predictClientMovement(
                        entity: -1, origin: start, presence: .normal, isOnGround: false, velocity: velocity,
                        commandMove: steering, commandFrames: 30, maximumFrames: 30, frameTime: 0.1,
                        stopEvents: [
                            .enterWater, .enterSlime, .enterLava, .hitGroundDamage, .touchJumpPad, .touchTeleporter,
                            .hitGroundArea,
                        ], stopArea: other, visualize: false, engine: engine) ?? AASClientMove()
                guard move.frames < 30, move.stopEvent.isDisjoint(with: [.enterSlime, .enterLava, .hitGroundDamage]),
                    !move.stopEvent.isDisjoint(with: [.hitGroundArea, .touchJumpPad, .touchTeleporter]),
                    !areas.contains(move.endArea)
                else { continue }
                let across = Self.truncatedInt32(
                    Double(steering.x * steering.x + steering.y * steering.y).squareRoot())
                for area in areas where isJumpPadArea(area) {
                    if construction.hasReachability(from: area, to: other) { continue }
                    let reachability = AASReachability(
                        area: move.endArea, face: Self.truncatedInt32(velocity.z), edge: across, start: start,
                        end: centre, travelType: type, travelTime: Self.travelTime(settings.airControlledJumpPadTime))
                    if !addReachability(reachability, from: area, engine: engine) { return false }
                }
            }
        }
        return true
    }
}
