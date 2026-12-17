// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Foundation

extension AASReplay {
    /// Asks for the best reachable area round a random point and box, the point's reachability area index, and a
    /// random area's travel time, predicates, reachability count and measures (`BestAreas`).
    ///
    /// - Parameter draws: The step's draws.
    mutating func bestArea(_ draws: inout AASDraws) {
        let origin = draws.point(in: world)
        var mins = Vector3.zero
        var maxs = Vector3.zero
        for axis in 0..<3 {
            mins[axis] = Float(-draws.choice(33))
            maxs[axis] = Float(draws.choice(33))
        }
        let best = world.bestReachableArea(at: origin, mins: mins, maxs: maxs, engine: engine)
        let index = world.reachabilityAreaIndex(at: origin, engine: engine)
        let area = draws.area(in: world)
        let other = draws.openPoint(in: world, engine: engine)
        let predicates = [
            world.isCrouchArea(area), world.isSwimArea(area), world.isGroundedArea(area), world.isLadderArea(area),
            world.isJumpPadArea(area), world.isDoNotEnterArea(area),
        ]
        write([
            "bestarea", origin.spacedBits, String(best.area), best.goalOrigin.spacedBits, String(index), String(area),
            String(world.areaTravelTime(area, from: origin, to: other)), predicates.map { $0 ? "1" : "0" }.joined(),
            String(world.reachabilityCount(ofArea: area, engine: engine)),
            [world.volume(ofArea: area), world.groundSurfaceArea(ofArea: area)].spacedBits,
        ])
    }

    /// Asks for a random goal area from a random area, with the library's generator (`RandomGoals`).
    ///
    /// - Parameter draws: The step's draws.
    mutating func randomGoal(_ draws: inout AASDraws) {
        let area = draws.area(in: world)
        let flags = Self.routeFlags[draws.choice(8)]
        let goal = world.randomGoalArea(from: area, flags: flags, random: &libraryRandom, engine: engine)
        write([
            "randomgoal", String(area), Self.hex(flags.rawValue), goal == nil ? "0" : "1", String(goal?.area ?? 0),
            (goal?.origin ?? .zero).spacedBits,
        ])
    }

    /// Walks the reachabilities of a random area, or of an area out of range, and reads a reachability by a
    /// number that may be out of range (`ReachabilityWalk`).
    ///
    /// The walk stops at 0 or after 300 numbers, as the capture's does.
    ///
    /// - Parameter draws: The step's draws.
    mutating func reachabilityWalk(_ draws: inout AASDraws) {
        let area =
            draws.choice(4) != 0 ? draws.area(in: world) : draws.choice(2) != 0 ? 0 : Int32(world.file.areas.count)
        var walked: [Int32] = []
        var number: Int32 = 0
        repeat {
            number = world.nextReachability(ofArea: area, after: number, engine: engine)
            walked.append(number)
        } while number != 0 && walked.count < 300
        let reach = world.reachability(Int32(draws.choice(world.file.reachabilities.count + 2) - 1))
        let fields = [reach.area, reach.face, reach.edge].map(String.init) + [Self.hex(reach.travelType)]
        write(
            ["reachwalk", String(area)] + walked.map(String.init) + [
                (fields + [String(reach.travelTime), reach.start.spacedBits, reach.end.spacedBits])
                    .joined(separator: " ")
            ])
    }

    /// Writes the reachabilities of each of the first 64 models, for every walk step (`ReachabilityWalk`).
    mutating func writeModelReachabilities() {
        for model: Int32 in 0..<64 {
            var row = ["models", String(model)]
            var number: Int32 = 0
            repeat {
                number = world.nextModelReachability(after: number, model: model)
                row.append(String(number))
            } while number != 0
            write(row)
        }
    }

    /// Asks for the area a jump pad near a random point and box sends a player to (`JumpPads`).
    ///
    /// - Parameter draws: The step's draws.
    mutating func jumpPad(_ draws: inout AASDraws) {
        let origin = draws.point(in: world)
        var mins = Vector3.zero
        var maxs = Vector3.zero
        for axis in 0..<3 {
            mins[axis] = Float(-8 - draws.choice(64))
            maxs[axis] = Float(8 + draws.choice(64))
        }
        let area = world.bestReachableFromJumpPadArea(
            at: origin, mins: mins, maxs: maxs, visualize: false, engine: engine)
        write(["jumppad", origin.spacedBits, String(area)])
    }

    /// Closes, opens or asks about a random area, or one out of range (`EnableAreas`).
    ///
    /// - Parameter draws: The step's draws.
    mutating func enableArea(_ draws: inout AASDraws) {
        let area =
            draws.choice(8) != 0 ? draws.area(in: world) : draws.choice(2) != 0 ? 0 : Int32(world.file.areas.count)
        let enable = Int32(draws.choice(3) - 1)
        let result = world.enableRoutingArea(area, enable: enable, engine: engine)
        write(["enable", String(area), String(enable), result ? "1" : "0"])
    }
}
