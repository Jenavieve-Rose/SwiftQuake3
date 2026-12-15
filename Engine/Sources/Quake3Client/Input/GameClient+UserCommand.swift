// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3Foundation
import Quake3Networking

extension GameClient {
    /// Returns the frame's command: the buttons, the movement of keys, mouse and joystick, and the view's angles
    /// (`CL_CreateCmd`, `cl_input.c`).
    ///
    /// The arithmetic follows id's: speeds are single precision, a C `double` where id's code has one, and a cast to
    /// an integer cuts the fraction off.
    ///
    /// - Returns: The command.
    func createCommand() -> UserCommand {
        let oldAngles = level.viewAngles
        adjustAngles()
        var command = UserCommand()
        command.buttons = input.takeButtons(catchers: keyCatchers, isAnyKeyDown: keys.heldCount > 0)
        keyMove(&command)
        mouseMove(&command)
        joystickMove(&command)
        if level.viewAngles.x - oldAngles.x > 90 {
            level.viewAngles.x = oldAngles.x + 90
        } else if oldAngles.x - level.viewAngles.x > 90 {
            level.viewAngles.x = oldAngles.x - 90
        }
        command.weapon = UInt8(truncatingIfNeeded: level.cgameCommandValue)
        command.serverTime = level.serverTime
        command.angles = SIMD3(
            Int32(QuakeAngle.short(level.viewAngles.x)), Int32(QuakeAngle.short(level.viewAngles.y)),
            Int32(QuakeAngle.short(level.viewAngles.z)))
        return command
    }

    /// Returns the speed of turning keys this frame, in degrees for each degree a second of `cl_yawspeed`.
    ///
    /// - Returns: `0.001` times the frame's milliseconds, times `cl_anglespeedkey` while `+speed` is held.
    private func angleSpeed() -> Float {
        let speed = 0.001 * Double(frameTime)
        return input.isActive(.speed) ? Float(speed * Double(variables.number("cl_anglespeedkey"))) : Float(speed)
    }

    /// A Boolean value that indicates whether the player runs: `+speed` held or `cl_run` set, but not both.
    ///
    /// As in id's code, the button's 0 or 1 is combined with the variable's integer by an exclusive or.
    private var isRunning: Bool { (input.isActive(.speed) ? 1 : 0) ^ variables.integer("cl_run") != 0 }

    /// Turns the view by the turning and looking keys (`CL_AdjustAngles`).
    private func adjustAngles() {
        let speed = angleSpeed()
        let yaw = variables.number("cl_yawspeed")
        let pitch = variables.number("cl_pitchspeed")
        if !input.isActive(.strafe) {
            level.viewAngles.y -= speed * yaw * input.fraction(of: .right, frameTime: eventTime)
            level.viewAngles.y += speed * yaw * input.fraction(of: .left, frameTime: eventTime)
        }
        level.viewAngles.x -= speed * pitch * input.fraction(of: .lookUp, frameTime: eventTime)
        level.viewAngles.x += speed * pitch * input.fraction(of: .lookDown, frameTime: eventTime)
    }

    /// Returns a movement cut to a byte (`ClampChar`).
    ///
    /// - Parameter value: The movement.
    /// - Returns: The movement, from -128 to 127.
    private static func clamp(_ value: Int32) -> Int8 { Int8(max(-128, min(127, value))) }

    /// Returns `value` plus `step`, cut to an integer as C's `int += float` does.
    ///
    /// - Parameters:
    ///   - value: The integer.
    ///   - step: What is added.
    /// - Returns: The sum without its fraction.
    private static func add(_ value: Int32, _ step: Float) -> Int32 {
        Int32(truncatingLikeX86: Double(Float(value) + step))
    }

    /// Sets the command's movement by the movement keys (`CL_KeyMove`).
    ///
    /// - Parameter command: The command.
    private func keyMove(_ command: inout UserCommand) {
        let speed: Float
        if isRunning {
            speed = 127
            command.buttons &= ~UserCommandButton.walking
        } else {
            command.buttons |= UserCommandButton.walking
            speed = 64
        }
        var forward: Int32 = 0
        var side: Int32 = 0
        var up: Int32 = 0
        if input.isActive(.strafe) {
            side = Self.add(side, speed * input.fraction(of: .right, frameTime: eventTime))
            side = Self.add(side, -(speed * input.fraction(of: .left, frameTime: eventTime)))
        }
        side = Self.add(side, speed * input.fraction(of: .moveRight, frameTime: eventTime))
        side = Self.add(side, -(speed * input.fraction(of: .moveLeft, frameTime: eventTime)))
        up = Self.add(up, speed * input.fraction(of: .moveUp, frameTime: eventTime))
        up = Self.add(up, -(speed * input.fraction(of: .moveDown, frameTime: eventTime)))
        forward = Self.add(forward, speed * input.fraction(of: .forward, frameTime: eventTime))
        forward = Self.add(forward, -(speed * input.fraction(of: .back, frameTime: eventTime)))
        command.forward = Self.clamp(forward)
        command.right = Self.clamp(side)
        command.up = Self.clamp(up)
    }

    /// Turns the view or moves by the mouse, and starts counting the next frame's (`CL_MouseMove`).
    ///
    /// - Parameter command: The command.
    private func mouseMove(_ command: inout UserCommand) {
        let index = level.mouseIndex
        var x: Float
        var y: Float
        if variables.integer("m_filter") != 0 {
            x = Float(Double(level.mouseX[0] &+ level.mouseX[1]) * 0.5)
            y = Float(Double(level.mouseY[0] &+ level.mouseY[1]) * 0.5)
        } else {
            x = Float(level.mouseX[index])
            y = Float(level.mouseY[index])
        }
        level.mouseIndex ^= 1
        level.mouseX[level.mouseIndex] = 0
        level.mouseY[level.mouseIndex] = 0
        let rate = Float(sqrt(Double(x * x + y * y)) / Double(Float(input.frameMilliseconds)))
        var sensitivity = variables.number("sensitivity") + rate * variables.number("cl_mouseAccel")
        sensitivity *= level.cgameSensitivity
        if rate != 0, variables.integer("cl_showMouseRate") != 0 {
            print(
                "\(Double(rate).fixedPointText(fractionDigits: 6)) : \(Double(sensitivity).fixedPointText(fractionDigits: 6))\n"
            )
        }
        x *= sensitivity
        y *= sensitivity
        guard x != 0 || y != 0 else { return }
        let isStrafing = input.isActive(.strafe)
        if isStrafing {
            command.right = Self.clamp(Self.add(Int32(command.right), variables.number("m_side") * x))
        } else {
            level.viewAngles.y -= variables.number("m_yaw") * x
        }
        if (input.isMouseLooking || variables.integer("cl_freelook") != 0) && !isStrafing {
            level.viewAngles.x += variables.number("m_pitch") * y
        } else {
            command.forward = Self.clamp(Self.add(Int32(command.forward), -(variables.number("m_forward") * y)))
        }
    }

    /// Turns the view or moves by the joystick's axes (`CL_JoystickMove`).
    ///
    /// - Parameter command: The command.
    private func joystickMove(_ command: inout UserCommand) {
        if !isRunning {
            command.buttons |= UserCommandButton.walking
        }
        let speed = angleSpeed()
        let side = level.joystickAxes[0]
        let forward = level.joystickAxes[1]
        if !input.isActive(.strafe) {
            level.viewAngles.y += speed * variables.number("cl_yawspeed") * Float(side)
        } else {
            command.right = Self.clamp(Int32(command.right) &+ side)
        }
        if input.isMouseLooking {
            level.viewAngles.x += speed * variables.number("cl_pitchspeed") * Float(forward)
        } else {
            command.forward = Self.clamp(Int32(command.forward) &+ forward)
        }
        command.up = Self.clamp(Int32(command.up) &+ level.joystickAxes[2])
    }
}
