// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3TestSupport

/// The map alone as the world of a move, as the capture's `Trace` and `PointContents` give it.
///
/// A trace ends on the map as `SV_Trace` does before it looks at entities (`sv_world.c`), hitting the world or
/// nothing, and contents are the map's.
///
/// ```swift
/// var world = MapWorld(map: map)
/// move.run(in: &world)
/// ```
struct MapWorld: MovementWorld, ~Copyable {
    /// The map.
    let map: CollisionMap

    /// The scratch memory of every trace.
    private var workspace = TraceWorkspace()

    /// Creates the world of a map.
    ///
    /// - Parameter map: The map.
    init(map: CollisionMap) { self.map = map }

    /// Returns what the map holds at a point (`CM_PointContents`).
    ///
    /// - Parameters:
    ///   - point: The point, in world units.
    ///   - skipping: The entity to leave out, which a map without entities ignores.
    /// - Returns: The contents of every brush the point is inside.
    func contents(at point: Vector3, skipping: Int32) -> ContentFlags { map.contents(at: point) }

    /// Returns where a box moving through the map stops, and whether the world stopped it (`CM_BoxTrace`).
    ///
    /// - Parameters:
    ///   - start: Where the box's origin starts, in world units.
    ///   - end: Where it would end if nothing were in the way.
    ///   - box: The box around the origin.
    ///   - skipping: The entity to leave out, which a map without entities ignores.
    ///   - mask: The contents that stop the box.
    /// - Returns: The trace; its entity is the world when the box stopped short, and none when it didn't.
    mutating func trace(from start: Vector3, to end: Vector3, box: Bounds, skipping: Int32, mask: ContentFlags)
        -> GameTrace
    {
        let result = map.trace(TraceQuery(start: start, end: end, box: box, mask: mask), using: &workspace)
        return GameTrace(result, entity: result.fraction != 1 ? GameRules.worldEntity : GameRules.noEntity)
    }
}

extension MovementReplay {
    /// Runs `trajectories seed count`: where each trajectory is, and how fast it goes, at a time around its
    /// start (`Trajectories`).
    ///
    /// - Parameter step: The step.
    /// - Returns: A row for each trajectory.
    func trajectories(_ step: ReferenceTrace.Step) -> [[String]] {
        var draws = MovementDraws(seed: step.number(0))
        return (0..<step.number(1)).map { _ in
            let trajectory = draws.trajectory()
            let time = trajectory.time &+ draws.choice(8000) &- 2000
            let words =
                StateWords.words(of: trajectory.position(at: time))
                + StateWords.words(of: trajectory.velocity(at: time))
            return ["trajectory", StateWords.hexadecimal(words)]
        }
    }

    /// Runs `grabs seed count`: whether a player may take an item in a game type, and whether it is near enough
    /// (`Grabs`).
    ///
    /// - Parameter step: The step.
    /// - Returns: A row for each item.
    func grabs(_ step: ReferenceTrace.Step) -> [[String]] {
        var draws = MovementDraws(seed: step.number(0))
        return (0..<step.number(1)).map { _ in
            var player = PlayerState()
            var entity = EntityState()
            entity.modelIndex = 1 + draws.choice(Int32(GameItem.all.count - 1))
            entity.modelIndex2 = draws.choice(2)
            let gameType = draws.choice(8)
            player[.health] = draws.choice(300) - 50
            player[.maximumHealth] = 50 + draws.choice(100)
            player[.armour] = draws.choice(300)
            player[.holdableItem] = draws.choice(3)
            for weapon in Int32(0)..<16 { player[ammunitionFor: weapon] = draws.choice(250) }
            player[.team] = draws.choice(4)
            player[.redFlag] = draws.choice(2)
            player[.blueFlag] = draws.choice(2)
            player[.neutralFlag] = draws.choice(2)
            entity.position = draws.trajectory()
            let time = entity.position.time &+ draws.choice(3000)
            player.origin = entity.position.position(at: time)
            for axis in 0..<3 { player.origin[axis] += Float(draws.choice(121) - 60) }
            let grabbed = GameItem.canBeGrabbed(entity, by: player, in: gameType)
            let touched = GameItem.isTouched(by: player, entity: entity, at: time)
            return ["grab", grabbed ? "1" : "0", touched ? "1" : "0"]
        }
    }

    /// Runs `jumppads seed count`: a player that touches a jump pad, and the player afterwards (`JumpPads`).
    ///
    /// - Parameter step: The step.
    /// - Returns: A row for each pad.
    func jumpPads(_ step: ReferenceTrace.Step) -> [[String]] {
        var draws = MovementDraws(seed: step.number(0))
        return (0..<step.number(1)).map { _ in
            var player = PlayerState()
            var pad = EntityState()
            player.movement = draws.choice(4) != 0 ? .normal : .noClip
            player[.flight] = draws.choice(5) == 0 ? 1 : 0
            player.jumpPadEntity = 100 + draws.choice(3)
            player.movementFrameCount = draws.choice(64)
            player.eventSequence = draws.choice(10)
            pad.number = 100 + draws.choice(3)
            for axis in 0..<3 { pad.origin2[axis] = draws.choice(6) != 0 ? draws.signed() * 900 : 0 }
            player.touchJumpPad(pad)
            return ["pad", StateWords.hexadecimal(StateWords.words(of: player))]
        }
    }

    /// Runs `items`: every item of the list, and the one each pickup name finds (`Items`).
    ///
    /// - Returns: A row for each item.
    func items() -> [[String]] {
        GameItem.all.enumerated().map { index, item in
            let found = item.pickupName.flatMap(GameItem.index(named:)) ?? -1
            let numbers = [index, Int(item.quantity), Int(item.kind.rawValue), Int(item.tag), found].map(String.init)
            let models = (0..<4).map { $0 < item.models.count ? item.models[$0] : "" }
            let names = [item.className, item.pickupName, item.pickupSound, item.icon].map { $0 ?? "" }
            return ["item"] + numbers + names + models + ["", item.sounds]
        }
    }

    /// Runs `finditem kind number`: the index of the item for a weapon, powerup or held item (`FindItem`).
    ///
    /// - Parameter step: The step.
    /// - Returns: The index, or -1 when there is none.
    func found(_ step: ReferenceTrace.Step) -> Int {
        let number = step.number(1)
        let index: Int? =
            switch step.field(0) {
            case "weapon": Weapon(rawValue: Int32(number)).flatMap(GameItem.index(arming:))
            case "powerup": Powerup(rawValue: number).flatMap(GameItem.index(granting:))
            case "holdable": HoldableItem(rawValue: Int32(number)).flatMap(GameItem.index(holding:))
            default: nil
            }
        return index ?? -1
    }
}
