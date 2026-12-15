// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
public import Quake3Networking

extension PlayerState {
    /// Turns the view to the command's angles plus the server's turn, holding the pitch within about 88 degrees
    /// up or down (`PM_UpdateViewAngles`, `bg_pmove.c`).
    ///
    /// A client that skips a full move still calls this. Nothing turns during an intermission, or a dead player.
    ///
    /// ```swift
    /// player.updateViewAngles(from: command)
    /// ```
    ///
    /// - Parameter command: The command, with the angles the client looks at, 65,536 to a turn.
    public mutating func updateViewAngles(from command: UserCommand) {
        if movementType == MovementType.intermission.rawValue
            || movementType == MovementType.singlePlayerIntermission.rawValue
        {
            return
        }
        if movementType != MovementType.spectator.rawValue && self[.health] <= 0 { return }
        for axis in 0..<3 {
            var angle = Int16(truncatingIfNeeded: command.angles[axis] &+ deltaAngles[axis])
            if axis == 0 {  // the pitch
                if angle > 16000 {
                    deltaAngles[axis] = 16000 &- command.angles[axis]
                    angle = 16000
                } else if angle < -16000 {
                    deltaAngles[axis] = -16000 &- command.angles[axis]
                    angle = -16000
                }
            }
            viewAngles[axis] = Float(angle) * GameMath.degreesPerShort
        }
    }
}

extension PlayerMover {
    /// Runs one step of the move: sets the flags the buttons control, turns the view, then moves the player by
    /// its kind of movement and plays what follows from it (`PmoveSingle`, `bg_pmove.c`).
    ///
    /// - Parameter world: The world to move through.
    mutating func runSingle<World: MovementWorld & ~Copyable>(in world: inout World) {
        move.touchedEntities = []
        move.waterType = []
        move.waterLevel = 0
        if move.player[.health] <= 0 { move.traceMask.remove(.body) }  // bodies fly through bodies
        readButtons()
        milliseconds = min(max(move.command.serverTime &- move.player.commandTime, 1), 200)
        move.player.commandTime = move.command.serverTime
        previousOrigin = move.player.origin
        previousVelocity = move.player.velocity
        frameTime = Float(milliseconds) * 0.001
        move.player.updateViewAngles(from: move.command)
        (forward, right, up) = GameMath.directions(of: move.player.viewAngles)
        if move.command.up < 10 { move.player.flags.remove(.jumpHeld) }
        // Whether the backpedalling animations play.
        if move.command.forward < 0 {
            move.player.flags.insert(.backwardsRun)
        } else if move.command.forward > 0 || move.command.right != 0 {
            move.player.flags.remove(.backwardsRun)
        }
        if move.player.movementType >= MovementType.dead.rawValue {
            move.command.forward = 0
            move.command.right = 0
            move.command.up = 0
        }
        switch move.player.movement {
        case .spectator:
            checkDuck(in: &world)
            flyMove(in: &world)
            dropTimers()
        case .noClip:
            noClipMove()
            dropTimers()
        case .freeze, .intermission, .singlePlayerIntermission:
            break  // no movement at all
        default:
            moveInWorld(&world)
        }
    }

    /// Sets the flags that the move's buttons control, talking, firing and having respawned, and lets talking
    /// hold every other button (the start of `PmoveSingle`, `bg_pmove.c`).
    private mutating func readButtons() {
        // Running clears walking, so walking can't hide footsteps.
        if abs(Int32(move.command.forward)) > 64 || abs(Int32(move.command.right)) > 64 {
            move.command.pressed.remove(.walking)
        }
        if move.command.pressed.contains(.talk) {
            move.player.effects.insert(.talking)
        } else {
            move.player.effects.remove(.talking)
        }
        // The flag that draws the lightning gun's beam.
        if !move.player.flags.contains(.respawned) && move.player.movementType != MovementType.intermission.rawValue
            && move.command.pressed.contains(.attack) && move.player[ammunitionFor: move.player.weapon] != 0
        {
            move.player.effects.insert(.firing)
        } else {
            move.player.effects.remove(.firing)
        }
        if move.player[.health] > 0 && move.command.pressed.isDisjoint(with: [.attack, .useHoldable]) {
            move.player.flags.remove(.respawned)
        }
        // Talking holds every other button, so a proxy can't fake the balloon.
        if move.command.pressed.contains(.talk) {
            move.command.pressed = .talk
            move.command.forward = 0
            move.command.right = 0
            move.command.up = 0
        }
    }

    /// Moves a player who is subject to the world: finds the water and the ground, moves by the player's state,
    /// then finds them again and handles the weapon, the animations and the sounds (the end of `PmoveSingle`).
    ///
    /// - Parameter world: The world to move through.
    private mutating func moveInWorld<World: MovementWorld & ~Copyable>(_ world: inout World) {
        setWaterLevel(in: &world)
        previousWaterLevel = move.waterLevel
        checkDuck(in: &world)
        traceGround(in: &world)
        if move.player.movementType == MovementType.dead.rawValue { deadMove() }
        dropTimers()
        if move.player[.flight] != 0 {
            flyMove(in: &world)  // no jumping, and its own friction
        } else if move.player.flags.contains(.grapplePull) {
            grappleMove()
            airMove(in: &world)  // a little wiggle room
        } else if move.player.flags.contains(.waterJump) {
            waterJumpMove(in: &world)
        } else if move.waterLevel > 1 {
            waterMove(in: &world)
        } else if isWalking {
            walkMove(in: &world)
        } else {
            airMove(in: &world)
        }
        animate()
        traceGround(in: &world)
        setWaterLevel(in: &world)
        runWeapon()
        torsoAnimation()
        footsteps()
        waterEvents()
        move.player.velocity = GameMath.snapped(move.player.velocity)  // less to send
    }
}
