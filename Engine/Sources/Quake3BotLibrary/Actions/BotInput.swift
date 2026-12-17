// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/botlib.h (`bot_input_t`, `ACTION_*`)

public import Quake3Foundation

/// What a bot wants to do this frame, gathered from its elementary actions (`bot_input_t`, `botlib.h`).
///
/// The game's bot code calls the actions (`EA_*`) during its think, which set flags, the weapon, the move and
/// the view here; it then reads the whole input back (`EA_GetInput`) and turns it into a user command, and resets
/// it (`EA_ResetInput`) for the next think.
///
/// ```swift
/// library.actions.attack(client: 2)
/// let input = library.actions.input(of: 2, thinkTime: 0.1)
/// ```
public struct BotInput: Sendable, Equatable {
    /// The seconds since the bot last thought (`thinktime`).
    public var thinkTime: Float = 0

    /// The direction to move in (`dir`), not necessarily of unit length.
    public var direction = Vector3()

    /// How fast to move, from −400 to 400 (`speed`).
    public var speed: Float = 0

    /// The angles to look along, in degrees: pitch, yaw and roll (`viewangles`).
    public var viewAngles = Vector3()

    /// The actions to take (`actionflags`).
    public var actions = BotActions()

    /// The weapon to hold (`weapon`), a `WP_*` number.
    public var weapon: Int32 = 0

    /// Creates an input that does nothing.
    public init() {}
}

/// The actions a bot takes in one think (`ACTION_*`, `botlib.h`).
///
/// The game reads them as bits of `bot_input_t.actionflags`; ``jumpedLastFrame`` is the library's own, which
/// stops a jump being held down over two thinks (`be_ea.c`).
///
/// ```swift
/// var actions: BotActions = [.attack, .moveForward]
/// actions.insert(.jump)
/// ```
public struct BotActions: OptionSet, Sendable, Hashable {
    /// The bits, as `actionflags` holds them.
    public let rawValue: Int32

    /// Creates a set of actions from its bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// Fire the weapon (`ACTION_ATTACK`).
    public static let attack = BotActions(rawValue: 0x000_0001)

    /// Use the held item (`ACTION_USE`).
    public static let use = BotActions(rawValue: 0x000_0002)

    /// Come back to life (`ACTION_RESPAWN`).
    public static let respawn = BotActions(rawValue: 0x000_0008)

    /// Jump (`ACTION_JUMP`).
    public static let jump = BotActions(rawValue: 0x000_0010)

    /// Move up, as swimming does (`ACTION_MOVEUP`).
    public static let moveUp = BotActions(rawValue: 0x000_0020)

    /// Crouch (`ACTION_CROUCH`).
    public static let crouch = BotActions(rawValue: 0x000_0080)

    /// Move down (`ACTION_MOVEDOWN`).
    public static let moveDown = BotActions(rawValue: 0x000_0100)

    /// Move forward (`ACTION_MOVEFORWARD`).
    public static let moveForward = BotActions(rawValue: 0x000_0200)

    /// Move back (`ACTION_MOVEBACK`).
    public static let moveBack = BotActions(rawValue: 0x000_0800)

    /// Move left (`ACTION_MOVELEFT`).
    public static let moveLeft = BotActions(rawValue: 0x000_1000)

    /// Move right (`ACTION_MOVERIGHT`).
    public static let moveRight = BotActions(rawValue: 0x000_2000)

    /// Jump on the next think rather than this one (`ACTION_DELAYEDJUMP`).
    public static let delayedJump = BotActions(rawValue: 0x000_8000)

    /// Show the talk balloon (`ACTION_TALK`).
    public static let talk = BotActions(rawValue: 0x001_0000)

    /// Make a gesture (`ACTION_GESTURE`).
    public static let gesture = BotActions(rawValue: 0x002_0000)

    /// Walk rather than run (`ACTION_WALK`).
    public static let walk = BotActions(rawValue: 0x008_0000)

    /// Signal yes to the team (`ACTION_AFFIRMATIVE`).
    public static let affirmative = BotActions(rawValue: 0x010_0000)

    /// Signal no to the team (`ACTION_NEGATIVE`).
    public static let negative = BotActions(rawValue: 0x020_0000)

    /// Signal going for the flag (`ACTION_GETFLAG`).
    public static let getFlag = BotActions(rawValue: 0x080_0000)

    /// Signal guarding the base (`ACTION_GUARDBASE`).
    public static let guardBase = BotActions(rawValue: 0x100_0000)

    /// Signal patrolling (`ACTION_PATROL`).
    public static let patrol = BotActions(rawValue: 0x200_0000)

    /// Signal follow me (`ACTION_FOLLOWME`).
    public static let followMe = BotActions(rawValue: 0x800_0000)

    /// The library's own mark that the bot jumped on its last think (`ACTION_JUMPEDLASTFRAME`, `be_ea.c`).
    ///
    /// It is 128, the same bit as ``crouch``, as in id's library: a bot that jumped reads as crouching on its next
    /// think, and a bot told to crouch can't jump in the same think.
    public static let jumpedLastFrame = BotActions(rawValue: 128)
}
