// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands

/// Something that happened outside the engine, with the time it happened (`sysEvent_t`, `qcommon.h`).
///
/// The window, the mouse, controllers and the terminal all turn what they get into these, so the host handles
/// every input in one order and a recorded session can be replayed. The value can cross from the thread that
/// made it to the host.
///
/// ```swift
/// queue.post(SystemEvent(time: now, kind: .key(.mouse1, isDown: true)))
/// ```
public struct SystemEvent: Equatable, Sendable {
    /// What happened.
    public enum Kind: Equatable, Sendable {
        /// A key or button went down, repeated or went up (`SE_KEY`).
        case key(KeyCode, isDown: Bool)

        /// A character was typed, as one byte of game text (`SE_CHAR`).
        case character(UInt8)

        /// The mouse moved by a number of counts, right and down being positive (`SE_MOUSE`).
        case mouseMoved(horizontal: Int32, vertical: Int32)

        /// A controller's axis moved to a position from -127 to 127 (`SE_JOYSTICK_AXIS`).
        case joystickAxis(Int, value: Int32)

        /// A line was entered at the terminal (`SE_CONSOLE`).
        case consoleLine(String)
    }

    /// The time of the event, in milliseconds since the engine started.
    public let time: Int32

    /// What happened.
    public let kind: Kind

    /// Creates an event.
    ///
    /// - Parameters:
    ///   - time: The time in milliseconds since the engine started.
    ///   - kind: What happened.
    public init(time: Int32, kind: Kind) {
        self.time = time
        self.kind = kind
    }
}
