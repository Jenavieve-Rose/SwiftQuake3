// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3Networking

/// The numbers a movement capture draws from id's `Q_rand`, in the order `Reference/id/movement.c` draws them.
///
/// A step of the capture holds only a seed and a count; the commands, trajectories, players and items come from
/// these draws, so the two files must draw the same numbers in the same order.
///
/// ```swift
/// var draws = MovementDraws(seed: 1001)
/// let command = draws.command(after: UserCommand())
/// ```
struct MovementDraws {
    /// The moves a command usually takes, drawn by index (`moves` in `DrawCommand`).
    private static let moves: [Int8] = [-127, -64, -10, 0, 0, 64, 127]

    /// id's generator.
    private var random: QuakeRandom

    /// Creates the draws of a step.
    ///
    /// - Parameter seed: The step's seed.
    init(seed: Int) { random = QuakeRandom(seed: Int32(truncatingIfNeeded: seed)) }

    /// Returns a whole number from 0 to `count` - 1, from the upper half of the next draw (`Choice`).
    ///
    /// - Parameter count: How many numbers there are to choose from.
    /// - Returns: The number.
    mutating func choice(_ count: Int32) -> Int32 { (random.next() >> 16 & 0xFFFF) % count }

    /// Returns a number from -1 to 1 (`Q_crandom`).
    ///
    /// - Returns: The number.
    mutating func signed() -> Float { random.nextSigned() }

    /// Returns a move: usually one of ``moves``, sometimes any from -128 to 127.
    ///
    /// - Returns: The move.
    private mutating func move() -> Int8 {
        choice(8) != 0 ? Self.moves[Int(choice(7))] : Int8(truncatingIfNeeded: choice(256) - 128)
    }

    /// Returns the next command: its time, turns, moves, buttons and weapon, drawn in that order (`DrawCommand`).
    ///
    /// - Parameter previous: The command before, which the time, the angles and the weapon go on from.
    /// - Returns: The command.
    mutating func command(after previous: UserCommand) -> UserCommand {
        var command = previous
        let roll = choice(40)
        if roll == 0 {
            command.serverTime &+= 300 + choice(1500)
        } else if roll == 1 {
            command.serverTime &-= choice(20)
        } else {
            command.serverTime &+= 1 + choice(80)
        }
        for axis in 0..<3 where choice(2) != 0 { command.angles[axis] &+= choice(8193) - 4096 }
        if choice(30) == 0 { command.angles[0] = choice(65536) - 32768 }
        command.forward = move()
        command.right = move()
        command.up = move()
        command.pressed = []
        if choice(3) == 0 { command.pressed.insert(.attack) }
        if choice(40) == 0 { command.pressed.insert(.talk) }
        if choice(20) == 0 { command.pressed.insert(.useHoldable) }
        if choice(30) == 0 { command.pressed.insert(.gesture) }
        if choice(5) == 0 { command.pressed.insert(.walking) }
        if choice(8) == 0 { command.weapon = UInt8(choice(12)) }
        return command
    }

    /// Returns a trajectory of any kind, each number drawn in order (`DrawTrajectory`).
    ///
    /// - Returns: The trajectory.
    mutating func trajectory() -> Trajectory {
        var trajectory = Trajectory()
        trajectory.kind = choice(6)
        trajectory.time = choice(10000)
        trajectory.duration = 1 + choice(5000)
        for axis in 0..<3 { trajectory.base[axis] = signed() * 2000 }
        for axis in 0..<3 { trajectory.delta[axis] = signed() * 800 }
        return trajectory
    }
}
