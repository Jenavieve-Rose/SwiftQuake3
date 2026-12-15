// SPDX-License-Identifier: GPL-2.0-or-later

/// The module's copy of a console variable (`vmCvar_t`, `q_shared.h`).
///
/// ``GameServices/registerVariable(named:defaultValue:flags:)`` makes one and ``GameServices/update(_:)`` refreshes
/// it when the variable changed, which the change count tells.
///
/// ```swift
/// var timeLimit = try services.registerVariable(named: "timelimit", defaultValue: "0", flags: [.serverInfo])
/// try services.update(&timeLimit)
/// ```
public struct GameVariable: Equatable, Sendable {
    /// The engine's handle of the variable.
    public var handle: Int

    /// How often the variable had changed when the copy was made; −1 before the first update.
    public var modificationCount: Int32

    /// The value as a float.
    public var value: Float

    /// The value as a whole number.
    public var integer: Int32

    /// The value as text, at most 255 bytes.
    public var text: String

    /// Creates a copy that the next update fills.
    ///
    /// - Parameter handle: The engine's handle of the variable.
    public init(handle: Int) {
        self.handle = handle
        modificationCount = -1
        value = 0
        integer = 0
        text = ""
    }
}

/// When console text the module sends runs (`cbufExec_t`, `q_shared.h`).
public enum ConsoleTiming: Int32, Sendable {
    /// At once, before the module goes on (`EXEC_NOW`).
    case now = 0

    /// Before what the console's buffer already holds (`EXEC_INSERT`).
    case insert = 1

    /// After what the console's buffer already holds (`EXEC_APPEND`).
    case append = 2
}

/// The parts of a local date, as C's `struct tm` has them (`qtime_t`, `q_shared.h`).
///
/// ``GameServices/realTime()`` makes one, for the game's log and its match times.
///
/// ```swift
/// let (_, date) = services.realTime()
/// let stamp = "\(date.hour):\(date.minute)"
/// ```
public struct GameDate: Equatable, Sendable {
    /// The second, from 0.
    public var second: Int32

    /// The minute, from 0.
    public var minute: Int32

    /// The hour, from 0.
    public var hour: Int32

    /// The day of the month, from 1.
    public var day: Int32

    /// The month, from 0 for January.
    public var month: Int32

    /// The year, from 1900.
    public var year: Int32

    /// The day of the week, from 0 for Sunday.
    public var weekday: Int32

    /// The day of the year, from 0.
    public var dayOfYear: Int32

    /// Whether summer time is on: 0 or 1.
    public var isSummerTime: Int32

    /// Creates a date from its parts.
    ///
    /// - Parameter fields: The nine parts in the order of `struct tm`; a missing part is 0.
    public init(fields: [Int32]) {
        let part = { (index: Int) in fields.indices.contains(index) ? fields[index] : 0 }
        second = part(0)
        minute = part(1)
        hour = part(2)
        day = part(3)
        month = part(4)
        year = part(5)
        weekday = part(6)
        dayOfYear = part(7)
        isSummerTime = part(8)
    }

    /// The parts in the order of `struct tm`.
    public var fields: [Int32] { [second, minute, hour, day, month, year, weekday, dayOfYear, isSummerTime] }
}
