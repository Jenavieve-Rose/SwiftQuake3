// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Who sees a variable, whether it is saved, and when it can change (`CVAR_*`, `q_shared.h`).
///
/// The bytecode modules pass these as numbers, so the bits are id's.
///
/// ```swift
/// try variables.register("name", defaultValue: "UnnamedPlayer", flags: [.userInfo, .archive])
/// ```
public struct ConsoleVariableFlags: OptionSet, Equatable, Hashable, Sendable {
    /// The flags as id's bits.
    public let rawValue: UInt32

    /// Creates flags from id's bits.
    ///
    /// - Parameter rawValue: The bits. Unknown ones are kept.
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    /// The variable is saved in `q3config.cfg` (`CVAR_ARCHIVE`).
    public static let archive = ConsoleVariableFlags(rawValue: 1)

    /// The variable is sent to the server when it connects or changes (`CVAR_USERINFO`).
    public static let userInfo = ConsoleVariableFlags(rawValue: 2)

    /// The variable is sent in answer to status requests from outside the game (`CVAR_SERVERINFO`).
    public static let serverInfo = ConsoleVariableFlags(rawValue: 4)

    /// The variable is copied to every client (`CVAR_SYSTEMINFO`).
    public static let systemInfo = ConsoleVariableFlags(rawValue: 8)

    /// The player can set the variable only on the command line (`CVAR_INIT`).
    public static let initialisation = ConsoleVariableFlags(rawValue: 16)

    /// A change by the player waits until the code that uses the variable registers it again (`CVAR_LATCH`).
    public static let latched = ConsoleVariableFlags(rawValue: 32)

    /// The player can't set the variable (`CVAR_ROM`).
    public static let readOnly = ConsoleVariableFlags(rawValue: 64)

    /// The player made the variable with `set` (`CVAR_USER_CREATED`).
    public static let userCreated = ConsoleVariableFlags(rawValue: 128)

    /// The variable can be set at any time and is not saved (`CVAR_TEMP`).
    public static let temporary = ConsoleVariableFlags(rawValue: 256)

    /// The player can set the variable only while cheats are on (`CVAR_CHEAT`).
    public static let cheat = ConsoleVariableFlags(rawValue: 512)

    /// `cvar_restart` leaves the variable alone (`CVAR_NORESTART`).
    public static let noRestart = ConsoleVariableFlags(rawValue: 1024)
}

/// A named setting that the console, scripts and game code can read and change (`cvar_t`, `q_shared.h`).
///
/// Values are text, with the number at their front read once. A variable is only changed through
/// ``ConsoleVariables``, which applies the rules its ``flags`` ask for.
///
/// ```swift
/// if let rate = variables["rate"], rate.integer < 1000 { warnAboutSlowRate() }
/// ```
public struct ConsoleVariable: Equatable, Sendable {
    /// The name, in the case it was first registered in.
    public let name: String

    /// The current value.
    public internal(set) var value: String {
        didSet {
            number = value.floatPrefix
            integer = value.integerPrefix
        }
    }

    /// The value `reset` gives back.
    public internal(set) var resetValue: String

    /// The value that waits for a restart, if the player set one.
    public internal(set) var latchedValue: String?

    /// The rules the variable follows.
    public internal(set) var flags: ConsoleVariableFlags

    /// A Boolean value that indicates whether the variable changed since someone last took the change.
    public internal(set) var isModified = true

    /// The number of times the variable was set or latched, its creation included.
    public internal(set) var modificationCount = 1

    /// The number at the front of the value, or 0.
    public private(set) var number: Float

    /// The whole number at the front of the value, or 0.
    public private(set) var integer: Int32

    /// Creates a variable at its default.
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - value: The value, which is also the reset value.
    ///   - flags: The rules.
    init(name: String, value: String, flags: ConsoleVariableFlags) {
        self.name = name
        self.value = value
        resetValue = value
        self.flags = flags
        number = value.floatPrefix
        integer = value.integerPrefix
    }

    /// Changes the value and counts the change.
    ///
    /// - Parameter value: The new value.
    mutating func change(to value: String) {
        self.value = value
        isModified = true
        modificationCount += 1
    }
}

/// A fast way back to a registered variable.
///
/// ``ConsoleVariables/register(_:defaultValue:flags:)`` gives one, and the bytecode modules hold its number. It
/// stays valid while the engine runs, except that `cvar_restart` can remove a variable the player made, after
/// which the handle finds nothing.
///
/// ```swift
/// let timescale = try variables.register("timescale", defaultValue: "1", flags: .cheat)
/// variables[timescale]?.number  // 1
/// ```
public struct ConsoleVariableHandle: RawRepresentable, Equatable, Hashable, Sendable {
    /// The variable's position in the order of registration.
    public let rawValue: Int

    /// Creates a handle from its number, such as one a bytecode module passes.
    ///
    /// - Parameter rawValue: The number. One that was never given out finds nothing.
    public init(rawValue: Int) { self.rawValue = rawValue }
}

/// A line the variables want on the console.
///
/// ``ConsoleVariables`` can't print, so it keeps these until ``CommandContext/printVariableNotices()`` takes
/// them.
///
/// ```swift
/// ConsoleNotice("cg_thirdPerson is cheat protected.\n")
/// ```
public struct ConsoleNotice: Equatable, Sendable {
    /// The text, with its line break.
    public let text: String

    /// A Boolean value that indicates whether the line shows only when `developer` is set.
    public let isForDevelopers: Bool

    /// Creates a notice.
    ///
    /// - Parameters:
    ///   - text: The text, with its line break.
    ///   - isForDevelopers: `true` to show it only to developers.
    public init(_ text: String, isForDevelopers: Bool = false) {
        self.text = text
        self.isForDevelopers = isForDevelopers
    }
}
