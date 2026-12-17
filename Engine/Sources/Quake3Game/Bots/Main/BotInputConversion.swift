// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.c (`AngleDifference`, `BotChangeViewAngle`, `BotChangeViewAngles`,
// `BotInputToUserCommand`), game/q_math.c (`AngleMod`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

/// The bot AI's arithmetic for turning a bot's view and making its move, as the bytecode does it.
///
/// `ai_main.c` turns a bot's view towards its ideal angles each frame and makes a user command from the input
/// the elementary actions collected. The bytecode does all of it in single precision: constants such as `0.45`
/// are rounded to a float once, a float stored to a `char` keeps the low 8 bits of its whole part, `abs` is the
/// whole-number `abs` of a float cut toward zero, and the angle a `short` holds wraps to 16 bits. These functions
/// follow those rules, so the moves equal `qagame.qvm`'s bit for bit (`bot-input.tsv`, from `Reference/botinput.py`).
///
/// ```swift
/// let command = BotInputConversion.userCommand(from: &input, deltaAngles: state.deltaAngles, time: 1_000)
/// ```
enum BotInputConversion {
    /// The view-turning factor of a bot without an enemy (`0.05f` in `BotChangeViewAngles`).
    static let idleViewFactor: Float = 0.05

    /// The most degrees a second a bot without an enemy turns (`360` in `BotChangeViewAngles`).
    static let idleMaximumChange: Float = 360

    /// The least of a bot's most degrees a second, whatever its character says (`240`).
    static let leastMaximumChange: Float = 240

    /// The damping of the overreacting view model, rounded once to a float (`0.45`).
    static let damping = Float(0.45)

    /// Returns the difference from `second` to `first` brought into -180 to 180, as long as both are in one turn
    /// (`AngleDifference`).
    ///
    /// ```swift
    /// BotInputConversion.angleDifference(350, 10)  // -20
    /// ```
    ///
    /// - Parameters:
    ///   - first: The angle to measure to, in degrees.
    ///   - second: The angle to measure from, in degrees.
    /// - Returns: `first - second`, less 360 when above 180 or plus 360 when below -180.
    static func angleDifference(_ first: Float, _ second: Float) -> Float {
        var difference = first - second
        if first > second {
            if difference > 180 { difference -= 360 }
        } else if difference < -180 {
            difference += 360
        }
        return difference
    }

    /// Returns `angle` turned towards `ideal` by at most `speed` degrees the short way round
    /// (`BotChangeViewAngle`).
    ///
    /// ```swift
    /// BotInputConversion.changedViewAngle(10, towards: 350, speed: 5)  // 5
    /// ```
    ///
    /// - Parameters:
    ///   - angle: The angle now, in degrees.
    ///   - ideal: The angle to turn to, in degrees.
    ///   - speed: The most to turn, in degrees.
    /// - Returns: The new angle, from 0 up to 360.
    static func changedViewAngle(_ angle: Float, towards ideal: Float, speed: Float) -> Float {
        let angle = GameMath.normalized360(angle)
        let ideal = GameMath.normalized360(ideal)
        if angle == ideal { return angle }
        var move = ideal - angle
        if ideal > angle {
            if move > 180 { move -= 360 }
        } else if move < -180 {
            move += 360
        }
        if move > 0 {
            if move > speed { move = speed }
        } else if move < -speed {
            move = -speed
        }
        return GameMath.normalized360(angle + move)
    }

    /// Turns a bot's pitch and yaw towards its ideal angles for one frame (the loop of `BotChangeViewAngles`).
    ///
    /// With `isChallenge` (`bot_challenge 1`) the view slows as it nears the ideal angles; otherwise it
    /// overreacts and is damped, as id's default does. A pitch above 180 is made negative before and after.
    ///
    /// ```swift
    /// BotInputConversion.changeView(&view, factor: 0.05, maximumChange: 360, isChallenge: false, thinkTime: 0.1)
    /// ```
    ///
    /// - Parameters:
    ///   - view: The bot's view angles, ideal angles and turning speeds, changed in place.
    ///   - factor: The share of the difference turned each frame, from the character or ``idleViewFactor``.
    ///   - maximumChange: The most degrees a second, from the character or ``idleMaximumChange``.
    ///   - isChallenge: Whether `bot_challenge` is set.
    ///   - thinkTime: The frame's length, in seconds.
    static func changeView(
        _ view: inout BotView, factor: Float, maximumChange: Float, isChallenge: Bool, thinkTime: Float
    ) {
        if view.ideal.x > 180 { view.ideal.x -= 360 }
        var maximumChange = maximumChange < leastMaximumChange ? leastMaximumChange : maximumChange
        maximumChange *= thinkTime
        for axis in 0..<2 {
            if isChallenge {
                let difference = Float(abs(Int32(truncating: angleDifference(view.angles[axis], view.ideal[axis]))))
                var speed = difference * factor
                if speed > maximumChange { speed = maximumChange }
                view.angles[axis] = changedViewAngle(view.angles[axis], towards: view.ideal[axis], speed: speed)
            } else {
                view.angles[axis] = GameMath.normalized360(view.angles[axis])
                view.ideal[axis] = GameMath.normalized360(view.ideal[axis])
                let difference = angleDifference(view.angles[axis], view.ideal[axis])
                let desired = difference * factor
                view.speeds[axis] += view.speeds[axis] - desired
                if view.speeds[axis] > 180 { view.speeds[axis] = maximumChange }
                if view.speeds[axis] < -180 { view.speeds[axis] = -maximumChange }
                var speed = view.speeds[axis]
                if speed > maximumChange { speed = maximumChange }
                if speed < -maximumChange { speed = -maximumChange }
                view.angles[axis] += speed
                view.angles[axis] = GameMath.normalized360(view.angles[axis])
                view.speeds[axis] *= damping * (1 - factor)
            }
        }
        if view.angles.x > 180 { view.angles.x -= 360 }
    }

    /// Returns the user command a bot's input makes, and changes the input as id does: a delayed jump becomes a
    /// jump, and the speed is scaled to a move (`BotInputToUserCommand`).
    ///
    /// The command's angles are the view angles less the player's delta angles, each kept to 16 bits as id's
    /// `short` does; the moves are the direction relative to the view (pitch only when the direction rises or
    /// falls) times the speed, then 127 more for each key the bot pressed, wrapping as a `char`.
    ///
    /// ```swift
    /// var input = BotInput()
    /// input.actions = [.moveForward, .attack]
    /// let command = BotInputConversion.userCommand(from: &input, deltaAngles: SIMD3(), time: 50)
    /// // command.forward == 127, command.buttons == 1
    /// ```
    ///
    /// - Parameters:
    ///   - input: The bot's input for the frame, changed in place.
    ///   - deltaAngles: The player's delta angles, in 16-bit steps.
    ///   - time: The server's time, in milliseconds.
    /// - Returns: The command.
    static func userCommand(from input: inout BotInput, deltaAngles: SIMD3<Int32>, time: Int32) -> UserCommand {
        var command = UserCommand()
        command.serverTime = time
        if input.actions.contains(.delayedJump) {
            input.actions.insert(.jump)
            input.actions.remove(.delayedJump)
        }
        command.buttons = buttons(of: input.actions).rawValue
        command.weapon = UInt8(truncatingIfNeeded: input.weapon)
        for axis in 0..<3 {
            let angle = GameMath.angleToShort(input.viewAngles[axis])
            command.angles[axis] = Int32(Int16(truncatingIfNeeded: angle &- deltaAngles[axis]))
        }
        let angles = Vector3(input.direction.z != 0 ? input.viewAngles.x : 0, input.viewAngles.y, 0)
        let (forward, right, _) = GameMath.directions(of: angles)
        input.speed = input.speed * 127 / 400
        command.forward = character(dot(forward, input.direction) * input.speed)
        command.right = character(dot(right, input.direction) * input.speed)
        let rise = Float(abs(Int32(truncating: forward.z)))
        command.up = character(rise * input.direction.z * input.speed)
        if input.actions.contains(.moveForward) { command.forward &+= 127 }
        if input.actions.contains(.moveBack) { command.forward &-= 127 }
        if input.actions.contains(.moveLeft) { command.right &-= 127 }
        if input.actions.contains(.moveRight) { command.right &+= 127 }
        if input.actions.contains(.jump) { command.up &+= 127 }
        if input.actions.contains(.crouch) { command.up &-= 127 }
        return command
    }

    /// Returns the command buttons a bot's actions press (the button lines of `BotInputToUserCommand`).
    ///
    /// Respawning presses attack, as a player's click does.
    ///
    /// - Parameter actions: The bot's actions.
    /// - Returns: The buttons.
    static func buttons(of actions: BotActions) -> CommandButtons {
        let pairs: [(BotActions, CommandButtons)] = [
            (.respawn, .attack), (.attack, .attack), (.talk, .talk), (.gesture, .gesture), (.use, .useHoldable),
            (.walk, .walking), (.affirmative, .affirmative), (.negative, .negative), (.getFlag, .getFlag),
            (.guardBase, .guardBase), (.patrol, .patrol), (.followMe, .followMe),
        ]
        var buttons = CommandButtons()
        for (action, button) in pairs where actions.contains(action) { buttons.insert(button) }
        return buttons
    }

    /// Returns the dot product of two vectors summed left to right in single precision (`DotProduct`).
    ///
    /// - Parameters:
    ///   - first: The first vector.
    ///   - second: The second vector.
    /// - Returns: `first.x * second.x + first.y * second.y + first.z * second.z`, in that order.
    static func dot(_ first: Vector3, _ second: Vector3) -> Float {
        let xy = first.x * second.x + first.y * second.y
        return xy + first.z * second.z
    }

    /// Returns a float stored to a C `char`: its whole part cut toward zero, keeping the low 8 bits.
    ///
    /// ```swift
    /// BotInputConversion.character(200.7)  // -56
    /// ```
    ///
    /// - Parameter value: The float.
    /// - Returns: The byte, as a signed number.
    static func character(_ value: Float) -> Int8 {
        Int8(truncatingIfNeeded: Int32(truncating: value))
    }
}

/// A bot's view as `BotChangeViewAngles` turns it: the angles it looks at, those it wants and how fast it turns.
///
/// The three fields are `bot_state_t`'s `viewangles`, `ideal_viewangles` and `viewanglespeed`; ``BotState``
/// keeps them, and ``NativeGame`` copies them out and back around ``BotInputConversion/changeView(_:factor:maximumChange:isChallenge:thinkTime:)``.
///
/// ```swift
/// var view = BotView(angles: state.viewAngles, ideal: state.idealViewAngles, speeds: state.viewAngleSpeed)
/// ```
struct BotView: Sendable, Equatable {
    /// The angles the bot looks at: pitch, yaw and roll in degrees (`viewangles`).
    var angles: Vector3

    /// The angles the bot wants to look at, in degrees (`ideal_viewangles`).
    var ideal: Vector3

    /// How fast the pitch and yaw turn in the overreacting model, in degrees a frame (`viewanglespeed`).
    var speeds: Vector3
}
