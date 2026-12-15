// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension TouchAction {
    /// A Boolean value that indicates whether the touch opens a door, which spectators may set off as well as
    /// teleporters (`Touch_DoorTrigger`, `g_mover.c`).
    var isDoorTrigger: Bool {
        switch self {
        case .doorTrigger: true
        case .item, .multiple, .push, .teleporter, .hurt, .platform, .platformCentre, .button: false
        }
    }
}

extension NativeGame {
    /// Runs an entity's touch function, where id calls the `touch` pointer.
    ///
    /// ```swift
    /// if let touch = entities[hit].touch { try run(touch, of: hit, by: number) }
    /// ```
    ///
    /// - Parameters:
    ///   - touch: The function.
    ///   - number: The entity touched.
    ///   - other: The entity touching it.
    /// - Throws: `EngineError` as the function does.
    mutating func run(_ touch: TouchAction, of number: Int, by other: Int) throws(EngineError) {
        switch touch {
        case .item: try touchItem(number, by: other)
        case .multiple:
            if entities[other].client != nil { try fireMultipleTrigger(number, activator: other) }
        case .push: touchJumpPad(number, by: other)
        case .teleporter: try touchTeleporter(number, by: other)
        case .hurt: try touchHurtTrigger(number, by: other)
        case .doorTrigger: try touchDoorTrigger(number, by: other)
        case .platform:
            guard let client = entities[other].client, clients[client].playerState[.health] > 0 else { return }
            if entities[number].moverState == .atSecondPosition { entities[number].nextThink = level.time &+ 1000 }
        case .platformCentre:
            guard entities[other].client != nil, let platform = entities[number].parent else { return }
            if entities[platform].moverState == .atFirstPosition { try useBinaryMover(platform, activator: other) }
        case .button:
            guard entities[other].client != nil else { return }
            if entities[number].moverState == .atFirstPosition { try useBinaryMover(number, activator: other) }
        }
    }

    /// Runs an entity's use function, where id calls the `use` pointer.
    ///
    /// ```swift
    /// if let use = entities[next].use { try run(use, of: next, other: number, activator: activator) }
    /// ```
    ///
    /// - Parameters:
    ///   - use: The function.
    ///   - number: The entity used.
    ///   - other: The entity that used it, such as the trigger whose targets fired.
    ///   - activator: The entity that set it all off, such as a player; `nil` for none.
    /// - Throws: `EngineError` as the function does.
    mutating func run(_ use: UseAction, of number: Int, other: Int?, activator: Int?) throws(EngineError) {
        switch use {
        case .item: try respawnItem(number)
        case .shooter: try useShooter(number)
        case .multiple:
            // id's `Use_Multi` reads the activator without checking it, so a use without one would crash there.
            if let activator { try fireMultipleTrigger(number, activator: activator) }
        case .targetPush: try useTargetPush(number, activator: activator)
        case .hurt: try toggleHurtTrigger(number)
        case .timer: try useTimer(number, activator: activator)
        case .give: try useTargetGive(number, activator: activator)
        case .removePowerups: try removePowerups(of: activator)
        case .delay: useTargetDelay(number, activator: activator)
        case .score:
            if let activator { try addScore(to: activator, at: entities[number].shared.origin, entities[number].count) }
        case .print: try useTargetPrint(number, activator: activator)
        case .speaker: useSpeaker(number, activator: activator)
        case .laser: try useLaser(number, activator: activator)
        case .teleporter: try useTargetTeleporter(number, activator: activator)
        case .relay: try useRelay(number, activator: activator)
        case .kill:
            if let activator {
                try damage(
                    activator, inflictor: nil, attacker: nil, amount: 100_000, flags: .noProtection, method: .telefrag)
            }
        case .binaryMover: try useBinaryMover(number, activator: activator)
        }
    }

    /// Runs a mover's reached function, where id calls the `reached` pointer.
    ///
    /// - Parameters:
    ///   - reached: The function.
    ///   - number: The mover.
    /// - Throws: `EngineError` as the function does.
    mutating func run(_ reached: ReachedAction, of number: Int) throws(EngineError) {
        switch reached {
        case .binaryMover: try reachBinaryMover(number)
        case .train: try reachTrain(number)
        }
    }

    /// Runs a mover's blocked function, where id calls the `blocked` pointer.
    ///
    /// - Parameters:
    ///   - blocked: The function.
    ///   - number: The mover.
    ///   - other: The entity in the way.
    /// - Throws: `EngineError` as the function does.
    mutating func run(_ blocked: BlockedAction, of number: Int, by other: Int?) throws(EngineError) {
        switch blocked {
        case .door: try blockDoor(number, by: other)
        }
    }
}
