// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_Reachability_Teleport`)

import Quake3Foundation

extension AASWorld {
    /// Makes the teleports from every teleporter area a teleporting trigger's brush touches to where the player
    /// ends up (`AAS_Reachability_Teleport`).
    ///
    /// The triggers are `trigger_teleport` entities and `trigger_multiple` entities. A `trigger_multiple` teleports through the `target_teleporter` it targets. The destination is the entity
    /// whose `targetname` the trigger names, of any class. Unless it is in a teleporter or jump pad area, the player
    /// is dropped 64 units from it crouching, then pushed at 400 units a second along its `angle` and predicted
    /// until it lands, touches a jump pad or teleporter, or enters liquid; a landing in slime or lava is warned of.
    /// Each reachability starts at the middle of the trigger's brush and carries the trigger's `bot_notteam` flags.
    ///
    /// - Parameter engine: Where messages are printed, what gives the brushes' bounds, and what the landing is
    ///   predicted through.
    mutating func makeTeleporterReachabilities(engine: some BotLibraryImport) {
        var entity = bspEntities.next(after: 0)
        while entity != 0 {
            defer { entity = bspEntities.next(after: entity) }
            guard let kind = className(ofEntity: entity, engine: engine),
                kind == "trigger_multiple" || kind == "trigger_teleport"
            else { continue }
            let model = entityValue("model", of: entity, engine: engine) ?? ""
            engine.print(.message, "\(kind) model = \"\(model)\"\n")
            let bounds = engine.modelBounds(model: Self.modelNumber(model), angles: .zero)
            guard var target = entityValue("target", of: entity, engine: engine) else {
                let place = [bounds.origin.x, bounds.origin.y, bounds.origin.z]
                    .map { Double($0).fixedPointText(fractionDigits: 0) }.joined(separator: " ")
                engine.print(.error, "\(kind) at \(place) without target\n")
                continue
            }
            if kind == "trigger_multiple" {
                guard let relay = self.entity(classNamed: "target_teleporter", named: target, engine: engine) else {
                    continue
                }
                guard let next = entityValue("target", of: relay, engine: engine) else {
                    engine.print(.error, "target_teleporter without target\n")
                    continue
                }
                target = next
            }
            guard let destination = self.entity(classNamed: nil, named: target, engine: engine) else {
                engine.print(.error, "teleporter without misc_teleporter_dest (\(target))\n")
                continue
            }
            guard let landing = teleportLanding(destination, target: target, engine: engine) else { continue }
            let mins = bounds.origin + bounds.mins
            let maxs = bounds.origin + bounds.maxs
            let middle = (mins + maxs) * 0.5
            let first = linkClientBox(mins: mins, maxs: maxs, entity: -1, presence: .crouch, engine: engine)
            if first == nil { engine.print(.message, "trigger_multiple not in any area\n") }
            let type = AASTravel.teleport.rawValue | teamTravelFlags(ofEntity: entity, engine: engine)
            var link = first
            while let current = link {
                link = links[current].nextArea
                let area = links[current].area
                guard isTeleporterArea(area) else { continue }
                let reachability = AASReachability(
                    area: landing.area, face: 0, edge: 0, start: middle, end: landing.point, travelType: type,
                    travelTime: Self.travelTime(settings.teleportTime))
                if !addReachability(reachability, from: area, engine: engine) { break }
            }
            links.unlink(from: first)
        }
    }

    /// Returns where and in which area a player teleported to a destination ends up, or `nil`, with an error
    /// printed, when the destination has no origin or is in solid.
    ///
    /// - Parameters:
    ///   - destination: The destination entity.
    ///   - target: Its name, for the messages.
    ///   - engine: Where messages are printed, and what the landing is predicted through.
    /// - Returns: The point and its area.
    private func teleportLanding(
        _ destination: Int32, target: String, engine: some BotLibraryImport
    ) -> (point: Vector3, area: Int32)? {
        guard let origin = bspEntities.vector(forKey: "origin", in: destination, engine: engine) else {
            engine.print(.error, "teleporter destination (\(target)) without origin\n")
            return nil
        }
        let area = areaNumber(at: origin, engine: engine)
        if isTeleporterArea(area) || isJumpPadArea(area) { return (origin, area) }
        var end = origin
        end.z -= 64
        let trace = traceClientBox(from: origin, to: end, presence: .crouch, passEntity: -1, engine: engine)
        if trace.startsInSolid {
            engine.print(.error, "teleporter destination (\(target)) in solid\n")
            return nil
        }
        let angle = bspEntities.float(forKey: "angle", in: destination, engine: engine) ?? 0
        let velocity = angle != 0 ? Angles(pitch: 0, yaw: angle, roll: 0).vectors.forward * 400 : Vector3.zero
        let move =
            predictClientMovement(
                entity: -1, origin: origin, presence: .normal, isOnGround: false, velocity: velocity,
                commandMove: .zero, commandFrames: 0, maximumFrames: 30, frameTime: 0.1,
                stopEvents: [
                    .hitGround, .enterWater, .enterSlime, .enterLava, .hitGroundDamage, .touchJumpPad,
                    .touchTeleporter,
                ], stopArea: 0, visualize: false, engine: engine) ?? AASClientMove()
        let landing = areaNumber(at: move.endPosition, engine: engine)
        if !move.stopEvent.isDisjoint(with: [.enterSlime, .enterLava]) {
            engine.print(.warning, "teleported into slime or lava at dest \(target)\n")
        }
        return (move.endPosition, landing)
    }

    /// Returns the first map entity with a `targetname`, and a class when one is given; `nil` when there is none.
    ///
    /// - Parameters:
    ///   - kind: The class wanted, or `nil` for any.
    ///   - name: The `targetname` wanted.
    ///   - engine: Where a number out of range is reported.
    /// - Returns: The entity's number.
    func entity(classNamed kind: String?, named name: String, engine: some BotLibraryImport) -> Int32? {
        var entity = bspEntities.next(after: 0)
        while entity != 0 {
            defer { entity = bspEntities.next(after: entity) }
            if let kind, className(ofEntity: entity, engine: engine) != kind { continue }
            if entityValue("targetname", of: entity, engine: engine) == name { return entity }
        }
        return nil
    }

    /// Returns the number of a brush model named `*n`, as `atoi(model + 1)` reads it.
    ///
    /// - Parameter model: The `model` value.
    /// - Returns: The number, 0 when there is none.
    static func modelNumber(_ model: String) -> Int32 {
        String(gameBytes: Array(model.gameBytes.dropFirst())).integerPrefix
    }
}
