// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation

/// The buttons that keys hold, and the clock the commands that move the player are made by (`cl_input.c`).
///
/// The client owns one. Key commands such as `+forward 119 1000` press and release its buttons; each frame,
/// ``GameClient`` reads how long each was down to make the frame's command. The mouse and the joystick are counted in
/// the level (``ClientLevel``), since a new level forgets them.
///
/// ```swift
/// var input = ClientInput()
/// _ = input.movement[MovementButton.forward.index].press(key: 119, time: 1000)
/// ```
struct ClientInput: Sendable {
    /// The number of numbered buttons: `+button0` to `+button15` (`in_buttons`).
    static let buttonCount = 16

    /// The movement buttons, each held by its commands.
    ///
    /// Each button is at its ``MovementButton/index``.
    var movement = [KeyButton](repeating: KeyButton(), count: MovementButton.allCases.count)

    /// The numbered buttons: 0 is `+attack`, 1 `+button1` and so on.
    var buttons = [KeyButton](repeating: KeyButton(), count: buttonCount)

    /// A Boolean value that indicates whether `+mlook` is held, so that the mouse looks up and down (`in_mlooking`).
    var isMouseLooking = false

    /// The length of the frame the last command was made in, at most 200 milliseconds (`frame_msec`).
    var frameMilliseconds: UInt32 = 0

    /// The event time of the frame the last command was made in (`old_com_frameTime`).
    var lastFrameTime: Int32 = 0

    /// Accesses a button.
    ///
    /// - Parameter slot: Which button.
    subscript(slot: ButtonSlot) -> KeyButton {
        get {
            switch slot {
            case .movement(let button): movement[button.index]
            case .numbered(let index): buttons[index]
            }
        }
        set {
            switch slot {
            case .movement(let button): movement[button.index] = newValue
            case .numbered(let index): buttons[index] = newValue
            }
        }
    }

    /// Returns the fraction of the frame a movement button was down, and starts counting again (`CL_KeyState`).
    ///
    /// - Parameters:
    ///   - button: The button.
    ///   - frameTime: The time of the frame's events.
    /// - Returns: The fraction, from 0 to 1.
    mutating func fraction(of button: MovementButton, frameTime: Int32) -> Float {
        movement[button.index].takeFraction(frameTime: frameTime, frameMilliseconds: frameMilliseconds)
    }

    /// Returns `true` if a movement button is down; otherwise, `false`.
    ///
    /// - Parameter button: The button.
    /// - Returns: Whether it is down.
    func isActive(_ button: MovementButton) -> Bool { movement[button.index].isActive }

    /// Returns the buttons of a command, and forgets which went down since the last one (`CL_CmdButtons`).
    ///
    /// - Parameters:
    ///   - catchers: Who gets the keys: anyone means the player is typing (`BUTTON_TALK`).
    ///   - isAnyKeyDown: A Boolean value that indicates whether a key is held (`BUTTON_ANY` when no one catches it).
    /// - Returns: The command's buttons.
    mutating func takeButtons(catchers: KeyCatchers, isAnyKeyDown: Bool) -> Int32 {
        var bits: Int32 = 0
        for index in 0..<15 {
            if buttons[index].isActive || buttons[index].wasPressed { bits |= 1 << index }
            buttons[index].wasPressed = false
        }
        if !catchers.isEmpty { bits |= UserCommandButton.talk }
        if isAnyKeyDown, catchers.isEmpty { bits |= UserCommandButton.any }
        return bits
    }
}

/// The bits of a command's buttons that the client sets itself (`BUTTON_*`, `q_shared.h`).
enum UserCommandButton {
    /// The player is typing or in a menu, which shows a balloon over them (`BUTTON_TALK`).
    static let talk: Int32 = 2

    /// The player walks rather than runs (`BUTTON_WALKING`).
    static let walking: Int32 = 16

    /// A key is held, which ends the intermission (`BUTTON_ANY`).
    static let any: Int32 = 2048
}

/// Which of the input's buttons a command holds.
enum ButtonSlot: Sendable {
    /// A movement button.
    case movement(MovementButton)

    /// A numbered button, from 0 to 15.
    case numbered(Int)
}
