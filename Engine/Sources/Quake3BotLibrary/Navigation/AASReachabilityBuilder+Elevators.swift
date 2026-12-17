// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_Reachability_Elevator`)

import Quake3Foundation

extension AASWorld {
    /// Makes the rides on `func_plat` elevators: from the areas around and on the platform at the bottom to the
    /// grounded areas around it at the top (`AAS_Reachability_Elevator`).
    ///
    /// The platform moves down by its `height` (its own height less its `lip`, 8 by default) at its `speed` (200 by
    /// default). Around the bottom, eight points on the platform's sides, each raised up to 16 times by 4 units
    /// until it is in a grounded or liquid area, and the middle of the platform at the top, give the start areas.
    /// Around the top, eight points on a box 4 units wider each round, for up to three rounds, give the end areas:
    /// each must be grounded, reachable in a straight line from above the platform, and not yet reachable from the
    /// start. A start that lies inside the platform's box, which grows with the rounds as id's did, is skipped. The
    /// reachability's face is the platform's model, its edge the height, and its time `rs_startelevator` plus the
    /// time to ride.
    ///
    /// - Parameter engine: Where messages are printed, what gives the platforms' bounds, and what the paths are
    ///   traced through.
    mutating func makeElevatorReachabilities(engine: some BotLibraryImport) {
        var entity = bspEntities.next(after: 0)
        while entity != 0 {
            defer { entity = bspEntities.next(after: entity) }
            guard className(ofEntity: entity, engine: engine) == "func_plat" else { continue }
            guard let model = entityValue("model", of: entity, engine: engine) else {
                engine.print(.error, "func_plat without model\n")
                continue
            }
            let modelNumber = Self.modelNumber(model)
            guard modelNumber > 0 else {
                engine.print(.error, "func_plat with invalid model number\n")
                continue
            }
            makeElevatorReachabilities(entity: entity, model: modelNumber, engine: engine)
        }
    }

    /// Makes the rides on one `func_plat`.
    ///
    /// - Parameters:
    ///   - entity: The platform's entity number.
    ///   - model: Its brush model's number.
    ///   - engine: Where messages are printed, what gives the bounds, and what the paths are traced through.
    private mutating func makeElevatorReachabilities(entity: Int32, model: Int32, engine: some BotLibraryImport) {
        let bounds = engine.modelBounds(model: model, angles: .zero)
        var mins = bounds.mins
        var maxs = bounds.maxs
        let origin = bspEntities.vector(forKey: "origin", in: entity, engine: engine) ?? .zero
        var lip = bspEntities.float(forKey: "lip", in: entity, engine: engine) ?? 0
        if lip == 0 { lip = 8 }
        var height = bspEntities.float(forKey: "height", in: entity, engine: engine) ?? 0
        if height == 0 { height = (maxs.z - mins.z) - lip }
        var speed = bspEntities.float(forKey: "speed", in: entity, engine: engine) ?? 0
        if speed == 0 { speed = 200 }
        var bottom = origin
        bottom.z -= height
        var platformBottom = bottom + (mins + maxs) * 0.5
        platformBottom.z = maxs.z - (origin.z - bottom.z) + 2
        var platformTop = bottom + (mins + maxs) * 0.5
        platformTop.z = maxs.z + 2
        mins -= 1
        maxs += 1
        let mids = (mins + maxs) * 0.5
        let type = AASTravel.elevator.rawValue | teamTravelFlags(ofEntity: entity, engine: engine)
        let time = Self.travelTime(settings.startElevatorTime + height * 100 / speed)
        for side in 0..<9 {
            guard
                let begin = elevatorStart(
                    side, origin, mins, maxs, mids, platformBottom, platformTop, engine: engine)
            else { continue }
            let (start, startArea) = begin
            var round = 0
            while round < 3 {
                defer { round += 1 }
                mins -= 4
                maxs += 4
                let corners = Self.boxSides(mins, maxs, mids)
                for corner in corners {
                    var top = Vector3(origin.x + corner.x, origin.y + corner.y, platformTop.z + 16)
                    guard let area = elevatorEnd(&top, from: platformTop, engine: engine), area != startArea,
                        isGroundedArea(area), !construction.hasReachability(from: startArea, to: area)
                    else { continue }
                    var direction = start - platformBottom
                    direction.normalize()
                    let ride = Vector3(start.x + 24 * direction.x, start.y + 24 * direction.y, start.z)
                    if (0..<3).allSatisfy({ ride[$0] >= origin[$0] + mins[$0] && ride[$0] <= origin[$0] + maxs[$0] }) {
                        continue
                    }
                    let reachability = AASReachability(
                        area: area, face: model, edge: Self.truncatedInt32(height), start: ride, end: top,
                        travelType: type, travelTime: time)
                    guard addReachability(reachability, from: startArea, engine: engine) else { continue }
                    round = 9999
                }
            }
        }
    }

    /// Returns the eight points on a box's sides, relative to its origin: the middles of the sides, then the
    /// corners, in id's order.
    ///
    /// - Parameters:
    ///   - mins: The box's lower corner.
    ///   - maxs: The box's upper corner.
    ///   - mids: The middle the side points use.
    /// - Returns: The points' x and y, with 0 heights.
    private static func boxSides(_ mins: Vector3, _ maxs: Vector3, _ mids: Vector3) -> [Vector3] {
        let xs = [mins.x, mids.x, maxs.x, mids.x, mins.x, maxs.x, maxs.x, mins.x]
        let ys = [mids.y, maxs.y, mids.y, mins.y, maxs.y, maxs.y, mins.y, mins.y]
        return (0..<8).map { Vector3(xs[$0], ys[$0], 0) }
    }

    /// Returns a ride's start point and area for one side of a platform at the bottom, or its middle; `nil` when
    /// the point is in solid.
    ///
    /// - Parameters:
    ///   - side: 0 to 7 for the points on the sides, 8 for the middle.
    ///   - origin: The platform's origin.
    ///   - mins: The platform's lower corner, a unit wider.
    ///   - maxs: Its upper corner, a unit wider.
    ///   - mids: The middle of that box.
    ///   - platformBottom: A point just above the platform at the bottom.
    ///   - platformTop: A point just above the platform at the top.
    ///   - engine: What the areas are found through.
    /// - Returns: The point and its area.
    private func elevatorStart(
        _ side: Int, _ origin: Vector3, _ mins: Vector3, _ maxs: Vector3, _ mids: Vector3, _ platformBottom: Vector3,
        _ platformTop: Vector3, engine: some BotLibraryImport
    ) -> (Vector3, Int32)? {
        if side == 8 {
            var top = platformTop
            top.z += 24
            guard areaNumber(at: top, engine: engine) != 0 else { return nil }
            var start = platformBottom
            start.z += 24
            return (start, areaNumber(at: top, engine: engine))
        }
        let corner = Self.boxSides(mins, maxs, mids)[side]
        var start = Vector3(origin.x + corner.x, origin.y + corner.y, platformBottom.z + 16)
        var area = areaNumber(at: start, engine: engine)
        for _ in 0..<16 {
            if area != 0, isGroundedArea(area) || isSwimArea(area) { return (start, area) }
            start.z += 4
            area = areaNumber(at: start, engine: engine)
        }
        return nil
    }

    /// Returns the area a ride ends in from a point beside the platform at the top, raising the point up to 16
    /// times by 4 units until it is in a grounded or liquid area that a crouching player above the platform can
    /// move to in a straight line; `nil` when it never is.
    ///
    /// - Parameters:
    ///   - point: The point, raised in place.
    ///   - platformTop: A point just above the platform at the top.
    ///   - engine: What the areas are found and the path traced through.
    /// - Returns: The area.
    private func elevatorEnd(_ point: inout Vector3, from platformTop: Vector3, engine: some BotLibraryImport)
        -> Int32?
    {
        var area = areaNumber(at: point, engine: engine)
        for _ in 0..<16 {
            if area != 0, isGroundedArea(area) || isSwimArea(area) {
                var start = platformTop
                start.z += 32
                var end = point
                end.z += 1
                let trace = traceClientBox(from: start, to: end, presence: .crouch, passEntity: -1, engine: engine)
                if trace.fraction >= 1 { return area }
            }
            point.z += 4
            area = areaNumber(at: point, engine: engine)
        }
        return nil
    }
}
