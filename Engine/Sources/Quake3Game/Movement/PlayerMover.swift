// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

/// One step of a player's movement, with the working values id keeps in `pml` (`pml_t`, `bg_local.h`).
///
/// ``PlayerMove/run(in:)`` makes one for each step of at most 66 milliseconds, runs it with ``runSingle(in:)``
/// and takes ``move`` back. The working values start at zero each step, as id clears `pml`, so the server and
/// a client never differ through something left over. Its parts are spread over the files `PlayerMover+*.swift`,
/// each named for the part of `bg_pmove.c` or `bg_slidemove.c` it ports.
///
/// ```swift
/// var mover = PlayerMover(move)
/// mover.runSingle(in: &world)
/// move = mover.move
/// ```
struct PlayerMover {
    /// The ground speed below which friction stops as if from this speed (`pm_stopspeed`).
    static let stopSpeed: Float = 100

    /// The share of the full speed a crouching player runs at (`pm_duckScale`).
    static let duckScale: Float = 0.25

    /// The share of the full speed a swimming player moves at (`pm_swimScale`).
    static let swimScale: Float = 0.5

    /// The acceleration on the ground (`pm_accelerate`).
    static let accelerate: Float = 10

    /// The acceleration in the air (`pm_airaccelerate`).
    static let airAccelerate: Float = 1

    /// The acceleration in water (`pm_wateraccelerate`).
    static let waterAccelerate: Float = 4

    /// The acceleration of flight and spectators (`pm_flyaccelerate`).
    static let flyAccelerate: Float = 8

    /// The friction of the ground (`pm_friction`).
    static let friction: Float = 6

    /// The friction of water, for each level of depth (`pm_waterfriction`).
    static let waterFriction: Float = 1

    /// The friction of flight (`pm_flightfriction`).
    static let flightFriction: Float = 3

    /// The friction of a spectator (`pm_spectatorfriction`).
    static let spectatorFriction: Float = 5

    /// The move being run, read and changed by each part (`pm`).
    var move: PlayerMove

    /// Where the view looks, flattened onto the ground by some moves (`pml.forward`).
    var forward = Vector3.zero

    /// The view's right, flattened onto the ground by some moves (`pml.right`).
    var right = Vector3.zero

    /// The view's up (`pml.up`).
    var up = Vector3.zero

    /// The length of the step in seconds (`pml.frametime`).
    var frameTime: Float = 0

    /// The length of the step in milliseconds, from 1 to 200 (`pml.msec`).
    var milliseconds: Int32 = 0

    /// A Boolean value that indicates whether the player stands on ground that is flat enough (`pml.walking`).
    var isWalking = false

    /// A Boolean value that indicates whether the ground trace hit anything, steep or not (`pml.groundPlane`).
    var hasGroundPlane = false

    /// The last trace down to the ground (`pml.groundTrace`).
    var groundTrace = GameTrace(TraceResult(reaching: .zero), entity: 0)

    /// The hardest the player hit a surface in a slide (`pml.impactSpeed`).
    var impactSpeed: Float = 0

    /// The player's origin before the step (`pml.previous_origin`).
    var previousOrigin = Vector3.zero

    /// The player's velocity before the step (`pml.previous_velocity`).
    var previousVelocity = Vector3.zero

    /// How deep the player was before the step moved it (`pml.previous_waterlevel`).
    var previousWaterLevel: Int32 = 0

    /// Creates a step of `move`.
    ///
    /// - Parameter move: The move, its command's time set to the end of this step.
    init(_ move: PlayerMove) { self.move = move }

    /// Adds an event the player's client predicts (`PM_AddEvent`).
    ///
    /// - Parameter event: The event.
    mutating func addEvent(_ event: EntityEvent) { move.player.addPredictableEvent(event) }

    /// Remembers that the player ran into an entity, once, and never the world (`PM_AddTouchEnt`).
    ///
    /// - Parameter entity: The number of the entity.
    mutating func addTouch(_ entity: Int32) {
        guard entity != GameRules.worldEntity, move.touchedEntities.count < PlayerMove.maximumTouches,
            !move.touchedEntities.contains(entity)
        else { return }
        move.touchedEntities.append(entity)
    }

    /// Starts a torso animation, unless the player is dead or not moving at all (`PM_StartTorsoAnim`).
    ///
    /// - Parameter animation: The animation.
    mutating func startTorso(_ animation: Animation) {
        if move.player.movementType >= MovementType.dead.rawValue { return }
        move.player.torsoAnimation =
            (move.player.torsoAnimation & Animation.toggleBit) ^ Animation.toggleBit
            | animation.rawValue
    }

    /// Starts a legs animation, unless one that must finish is playing (`PM_StartLegsAnim`).
    ///
    /// - Parameter animation: The animation.
    mutating func startLegs(_ animation: Animation) {
        if move.player.movementType >= MovementType.dead.rawValue || move.player.legsTimer > 0 { return }
        move.player.legsAnimation =
            (move.player.legsAnimation & Animation.toggleBit) ^ Animation.toggleBit
            | animation.rawValue
    }

    /// Starts a legs animation unless it is already playing (`PM_ContinueLegsAnim`).
    ///
    /// - Parameter animation: The animation.
    mutating func continueLegs(_ animation: Animation) {
        if move.player.legsAnimation & ~Animation.toggleBit == animation.rawValue || move.player.legsTimer > 0 {
            return
        }
        startLegs(animation)
    }

    /// Starts a torso animation unless it is already playing (`PM_ContinueTorsoAnim`).
    ///
    /// - Parameter animation: The animation.
    mutating func continueTorso(_ animation: Animation) {
        if move.player.torsoAnimation & ~Animation.toggleBit == animation.rawValue || move.player.torsoTimer > 0 {
            return
        }
        startTorso(animation)
    }

    /// Starts a legs animation even over one that must finish (`PM_ForceLegsAnim`).
    ///
    /// - Parameter animation: The animation.
    mutating func forceLegs(_ animation: Animation) {
        move.player.legsTimer = 0
        startLegs(animation)
    }

    /// Returns `velocity` with the part into a surface taken off, and a little more (`PM_ClipVelocity`).
    ///
    /// - Parameters:
    ///   - velocity: The velocity, or a direction, to clip.
    ///   - normal: The surface's normal.
    ///   - overbounce: How much more than the part into the surface to take off, such as ``GameRules/overclip``.
    /// - Returns: The velocity along the surface.
    static func clip(_ velocity: Vector3, to normal: Vector3, overbounce: Float = GameRules.overclip) -> Vector3 {
        var backoff = velocity.dot(normal)
        if backoff < 0 { backoff *= overbounce } else { backoff /= overbounce }
        return velocity - normal * backoff
    }

    /// Returns the factor that makes the command's moves a speed, with no extra speed on a diagonal
    /// (`PM_CmdScale`).
    ///
    /// - Parameter command: The command.
    /// - Returns: The player's speed over 127, times the longest move over the moves' length; 0 with no move.
    func commandScale(_ command: UserCommand) -> Float {
        let forwardMove = Int32(command.forward)
        let rightMove = Int32(command.right)
        let upMove = Int32(command.up)
        let longest = max(abs(forwardMove), abs(rightMove), abs(upMove))
        if longest == 0 { return 0 }
        let total = Float(forwardMove * forwardMove + rightMove * rightMove + upMove * upMove).squareRoot()
        return Float(move.player.speed) * Float(longest) / (127 * total)
    }

    /// Sets which way the legs face against the view, from 0 ahead round to 7 (`PM_SetMovementDir`).
    mutating func setMovementDirection() {
        let forwardMove = move.command.forward
        let rightMove = move.command.right
        if forwardMove != 0 || rightMove != 0 {
            let direction: Int32? =
                switch (rightMove.signum(), forwardMove.signum()) {
                case (0, 1): 0
                case (-1, 1): 1
                case (-1, 0): 2
                case (-1, -1): 3
                case (0, -1): 4
                case (1, -1): 5
                case (1, 0): 6
                case (1, 1): 7
                default: nil
                }
            if let direction { move.player.movementDirection = direction }
        } else if move.player.movementDirection == 2 {
            move.player.movementDirection = 1
        } else if move.player.movementDirection == 6 {
            move.player.movementDirection = 7
        }
    }
}
