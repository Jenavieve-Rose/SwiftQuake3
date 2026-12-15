// SPDX-License-Identifier: GPL-2.0-or-later

/// A button that keys hold, such as moving forward or firing (`kbutton_t`, `cl_input.c`).
///
/// Two keys can hold one button, say the up arrow and `W` for moving forward: the button is let go only when both are
/// up. A key's command (`+forward 119 1000`) names the key and the time it went down, so that a press and a release
/// in the same frame still count for the part of the frame between them. A command typed at the console names no
/// key: it holds the button until any release.
///
/// ```swift
/// var button = KeyButton()
/// button.press(key: 119, time: 1000)
/// button.release(key: 119, time: 1008, frameMilliseconds: 16)
/// let fraction = button.takeFraction(frameTime: 1016, frameMilliseconds: 16)  // 0.5
/// ```
struct KeyButton: Equatable, Sendable {
    /// The keys that hold the button, 0 for none and -1 for the console (`down`).
    var keys: SIMD2<Int32> = .zero

    /// The time the button went down, in the frame clock's milliseconds (`downtime`).
    var downTime: UInt32 = 0

    /// The milliseconds the button was down since it was last read, not counting the time it is down now (`msec`).
    var milliseconds: UInt32 = 0

    /// A Boolean value that indicates whether the button is down.
    var isActive = false

    /// A Boolean value that indicates whether the button went down since the last command was made (`wasPressed`).
    var wasPressed = false

    /// Holds the button down with a key (`IN_KeyDown`).
    ///
    /// - Parameters:
    ///   - key: The key's number, or -1 for the console.
    ///   - time: The time the key went down, or 0 when it isn't known.
    /// - Returns: `false` when two other keys already hold the button, which id reports; otherwise, `true`.
    mutating func press(key: Int32, time: UInt32) -> Bool {
        guard key != keys.x, key != keys.y else { return true }
        if keys.x == 0 {
            keys.x = key
        } else if keys.y == 0 {
            keys.y = key
        } else {
            return false
        }
        guard !isActive else { return true }
        downTime = time
        isActive = true
        wasPressed = true
        return true
    }

    /// Lets a key go of the button (`IN_KeyUp`).
    ///
    /// - Parameters:
    ///   - key: The key's number, or `nil` for the console, which lets the button go whatever holds it.
    ///   - time: The time the key went up, or 0 when it isn't known: then the button counts half a frame.
    ///   - frameMilliseconds: The length of the last frame that made a command.
    mutating func release(key: Int32?, time: UInt32, frameMilliseconds: UInt32) {
        guard let key else {
            keys = .zero
            isActive = false
            return
        }
        if keys.x == key {
            keys.x = 0
        } else if keys.y == key {
            keys.y = 0
        } else {
            return
        }
        guard keys == .zero else { return }
        isActive = false
        milliseconds &+= time != 0 ? time &- downTime : frameMilliseconds / 2
    }

    /// Returns the fraction of the frame the button was down, and starts counting again (`CL_KeyState`).
    ///
    /// - Parameters:
    ///   - frameTime: The time of the frame's events (`com_frameTime`).
    ///   - frameMilliseconds: The length of the frame.
    /// - Returns: The fraction, from 0 to 1.
    mutating func takeFraction(frameTime: Int32, frameMilliseconds: UInt32) -> Float {
        var count = Int32(bitPattern: milliseconds)
        milliseconds = 0
        if isActive {
            count = downTime == 0 ? frameTime : count &+ Int32(bitPattern: UInt32(bitPattern: frameTime) &- downTime)
            downTime = UInt32(bitPattern: frameTime)
        }
        let fraction = Float(count) / Float(frameMilliseconds)
        if fraction < 0 { return 0 }
        if fraction > 1 { return 1 }
        return fraction
    }
}

/// A movement button and the commands that hold it.
///
/// The raw value is the name after the `+` or `-` of its commands (`CL_InitInput`, `cl_input.c`).
enum MovementButton: String, CaseIterable, Sendable {
    /// Jumping or swimming up (`in_up`).
    case moveUp = "moveup"

    /// Crouching or swimming down (`in_down`).
    case moveDown = "movedown"

    /// Turning left, or stepping left while ``strafe`` is down (`in_left`).
    case left

    /// Turning right, or stepping right while ``strafe`` is down (`in_right`).
    case right

    /// Moving forward (`in_forward`).
    case forward

    /// Moving back (`in_back`).
    case back

    /// Looking up (`in_lookup`).
    case lookUp = "lookup"

    /// Looking down (`in_lookdown`).
    case lookDown = "lookdown"

    /// Turning keys and the mouse step sideways instead (`in_strafe`).
    case strafe

    /// Stepping left (`in_moveleft`).
    case moveLeft = "moveleft"

    /// Stepping right (`in_moveright`).
    case moveRight = "moveright"

    /// Running when `cl_run` is 0, walking when it is 1 (`in_speed`).
    case speed

    /// The button's place in ``ClientInput/movement``: its place in this type's cases.
    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
