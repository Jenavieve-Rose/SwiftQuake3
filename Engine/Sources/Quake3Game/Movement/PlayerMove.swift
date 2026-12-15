// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Foundation
public import Quake3Networking

/// One player's movement through a command: what goes in, and what comes out (`pmove_t`, `bg_public.h`).
///
/// The server runs one for each command a client sends, and the client runs the same to predict its own player,
/// so both must give the same result to the bit. Set the player, the command and the options, call
/// ``run(in:)``, then read the player back and the results: the entities touched, the box, the water and the
/// speed.
///
/// ```swift
/// var move = PlayerMove(player: client.player, command: command)
/// move.traceMask = .playerSolid
/// move.run(in: &world)
/// client.player = move.player
/// ```
public struct PlayerMove: Sendable {
    /// The most entities one move remembers touching (`MAXTOUCH`).
    public static let maximumTouches = 32

    /// The player, changed by the move (`ps`).
    public var player: PlayerState

    /// The command to run; the move changes its time and some of its buttons as it goes (`cmd`).
    public var command: UserCommand

    /// What stops the player (`tracemask`).
    public var traceMask: ContentFlags = .playerSolid

    /// A Boolean value that indicates whether the server turned footsteps off (`noFootsteps`, `dmflags` 32).
    public var noFootsteps = false

    /// A Boolean value that indicates whether a swing of the gauntlet would hit something (`gauntletHit`).
    public var gauntletHit = false

    /// A Boolean value that indicates whether the move goes in steps of ``fixedMilliseconds`` (`pmove_fixed`).
    public var isFixed = false

    /// The length of a step when ``isFixed`` is set, in milliseconds (`pmove_msec`).
    ///
    /// The game clamps it to 8 to 33 (`ClientThink_real`, `g_active.c`); a value under 1 counts as 1.
    public var fixedMilliseconds: Int32 = 8

    /// The entities the player ran into, in order, at most ``maximumTouches`` (`touchents`).
    public internal(set) var touchedEntities: [Int32] = []

    /// The player's box around its origin after the move (`mins`, `maxs`).
    public internal(set) var box = Bounds(minimum: .zero, maximum: .zero)

    /// The liquid the player is in (`watertype`).
    public internal(set) var waterType: ContentFlags = []

    /// How deep the player is: 0 out of liquid, 1 to the feet, 2 to the waist, 3 over the head (`waterlevel`).
    public internal(set) var waterLevel: Int32 = 0

    /// The player's speed along the ground, in units a second (`xyspeed`).
    public internal(set) var horizontalSpeed: Float = 0

    /// Creates a move of `player` through `command`.
    ///
    /// - Parameters:
    ///   - player: The player before the move.
    ///   - command: The command to run.
    public init(player: PlayerState, command: UserCommand) {
        self.player = player
        self.command = command
    }

    /// Runs the command, in steps of at most 66 milliseconds (or ``fixedMilliseconds``) (`Pmove`, `bg_pmove.c`).
    ///
    /// A command older than the player's last does nothing; one more than a second newer is cut to a second.
    ///
    /// - Parameter world: The world to move through.
    public mutating func run<World: MovementWorld & ~Copyable>(in world: inout World) {
        let finalTime = command.serverTime
        if finalTime < player.commandTime { return }
        if finalTime > player.commandTime &+ 1000 { player.commandTime = finalTime &- 1000 }
        player.movementFrameCount = (player.movementFrameCount &+ 1) & (1 << GameRules.movementFrameCountBits - 1)
        while player.commandTime != finalTime {
            var milliseconds = finalTime &- player.commandTime
            // id loops for ever on a step under 1 ms; the game clamps `pmove_msec` to 8 to 33 before this.
            let longest: Int32 = isFixed ? max(fixedMilliseconds, 1) : 66
            if milliseconds > longest { milliseconds = longest }
            command.serverTime = player.commandTime &+ milliseconds
            var mover = PlayerMover(self)
            mover.runSingle(in: &world)
            self = mover.move
            if player.flags.contains(.jumpHeld) { command.up = 20 }
        }
    }
}
