// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/be_ai_move.h (`bot_initmove_t`, `bot_moveresult_t`, `MOVE_*`, `MFL_*`, `MOVERESULT_*`,
// `RESULTTYPE_*`, `AVOID_*`)

public import Quake3Foundation

/// What the movement AI needs to know about a bot before it moves it (`bot_initmove_t`, `be_ai_move.h`).
///
/// The game's AI fills one from the bot's player state each frame and hands it to the movement AI's
/// `BotInitMoveState`; the movement AI keeps it in the bot's move state until the next frame.
///
/// ```swift
/// var move = BotInitialMove()
/// move.origin = state.origin
/// move.client = Int32(client)
/// move.thinkTime = state.thinkTime
/// ```
public struct BotInitialMove: Sendable, Equatable {
    /// The bot's origin (`origin`).
    public var origin = Vector3.zero

    /// The bot's velocity, in units a second (`velocity`).
    public var velocity = Vector3.zero

    /// The bot's eyes, from its origin (`viewoffset`).
    public var viewOffset = Vector3.zero

    /// The bot's entity (`entitynum`).
    public var entity: Int32 = 0

    /// The bot's client (`client`).
    public var client: Int32 = 0

    /// The time the bot thinks this frame, in seconds (`thinktime`).
    public var thinkTime: Float = 0

    /// How the bot stands, as `PRESENCE_*` bits (`presencetype`).
    public var presence: Int32 = 0

    /// The bot's view angles, in degrees (`viewangles`).
    public var viewAngles = Vector3.zero

    /// Movement flags to add to the ones the movement AI works out (`or_moveflags`).
    public var addedFlags = BotMovementFlags()

    /// Creates a move with everything zero.
    public init() {}
}

/// What the movement AI did with a bot this frame (`bot_moveresult_t`, `be_ai_move.h`).
///
/// `BotMoveToGoal` and `BotMoveInDirection` return one; the game's AI reads whether the bot is blocked or
/// stuck, and whether the movement AI wants the view or a weapon for the move.
///
/// ```swift
/// if result.isBlocked { try avoidObstacle(result.blockingEntity) }
/// if result.flags.contains(.movementViewSet) { state.idealViewAngles = result.idealViewAngles }
/// ```
public struct BotMoveResult: Sendable, Equatable {
    /// A Boolean value that indicates whether the movement failed (`failure`).
    public var isFailure = false

    /// Why the movement stopped, if it did (`type`).
    public var type = BotMoveResultType()

    /// A Boolean value that indicates whether something blocked the bot (`blocked`).
    public var isBlocked = false

    /// The entity that blocked the bot (`blockentity`).
    public var blockingEntity: Int32 = 0

    /// The travel type the bot used, a `TRAVEL_*` number (`traveltype`).
    public var travelType: Int32 = 0

    /// What the movement AI did with the view and weapon (`flags`).
    public var flags = BotMoveResultFlags()

    /// The weapon the movement needs, such as the rocket launcher for a rocket jump (`weapon`).
    public var weapon: Int32 = 0

    /// The direction the bot moved in (`movedir`).
    public var movementDirection = Vector3.zero

    /// The view angles the movement wants, in degrees (`ideal_viewangles`).
    public var idealViewAngles = Vector3.zero

    /// Creates a result that reports nothing.
    public init() {}
}

/// The ways a bot may move in a direction (`MOVE_*`, `be_ai_move.h`).
///
/// ```swift
/// let moved = try moveInDirection(state.moveState, direction: direction, speed: 400, type: .walk)
/// ```
public struct BotMovementType: OptionSet, Sendable, Hashable {
    /// The bits as the movement AI takes them.
    public let rawValue: Int32

    /// Creates a movement type from its bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// Walk (`MOVE_WALK`).
    public static let walk = BotMovementType(rawValue: 1)

    /// Crouch (`MOVE_CROUCH`).
    public static let crouch = BotMovementType(rawValue: 2)

    /// Jump (`MOVE_JUMP`).
    public static let jump = BotMovementType(rawValue: 4)

    /// Use the grappling hook (`MOVE_GRAPPLE`).
    public static let grapple = BotMovementType(rawValue: 8)

    /// Rocket jump (`MOVE_ROCKETJUMP`).
    public static let rocketJump = BotMovementType(rawValue: 16)

    /// Jump with the BFG (`MOVE_BFGJUMP`).
    public static let bfgJump = BotMovementType(rawValue: 32)
}

/// What a bot is doing as it moves (`MFL_*`, `be_ai_move.h`).
///
/// ```swift
/// move.addedFlags = state.walker > 0.5 ? .walk : []
/// ```
public struct BotMovementFlags: OptionSet, Sendable, Hashable {
    /// The bits as the movement AI keeps them.
    public let rawValue: Int32

    /// Creates flags from their bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// The bot is jumping a barrier (`MFL_BARRIERJUMP`).
    public static let barrierJump = BotMovementFlags(rawValue: 1)

    /// The bot is on the ground (`MFL_ONGROUND`).
    public static let onGround = BotMovementFlags(rawValue: 2)

    /// The bot is swimming (`MFL_SWIMMING`).
    public static let swimming = BotMovementFlags(rawValue: 4)

    /// The bot is against a ladder (`MFL_AGAINSTLADDER`).
    public static let againstLadder = BotMovementFlags(rawValue: 8)

    /// The bot is jumping out of water (`MFL_WATERJUMP`).
    public static let waterJump = BotMovementFlags(rawValue: 16)

    /// The bot was teleported (`MFL_TELEPORTED`).
    public static let teleported = BotMovementFlags(rawValue: 32)

    /// The grappling hook pulls the bot (`MFL_GRAPPLEPULL`).
    public static let grapplePull = BotMovementFlags(rawValue: 64)

    /// The bot uses the grappling hook (`MFL_ACTIVEGRAPPLE`).
    public static let activeGrapple = BotMovementFlags(rawValue: 128)

    /// The bot let the grappling hook go (`MFL_GRAPPLERESET`).
    public static let grappleReset = BotMovementFlags(rawValue: 256)

    /// The bot walks slowly (`MFL_WALK`).
    public static let walk = BotMovementFlags(rawValue: 512)
}

/// What the movement AI did with a bot's view and weapon (`MOVERESULT_*`, `be_ai_move.h`).
///
/// ```swift
/// if result.flags.contains(.waiting) { state.standTime = time }
/// ```
public struct BotMoveResultFlags: OptionSet, Sendable, Hashable {
    /// The bits as the result holds them.
    public let rawValue: Int32

    /// Creates flags from their bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// The bot looks where it moves (`MOVERESULT_MOVEMENTVIEW`).
    public static let movementView = BotMoveResultFlags(rawValue: 1)

    /// The bot looks where it swims (`MOVERESULT_SWIMVIEW`).
    public static let swimView = BotMoveResultFlags(rawValue: 2)

    /// The bot waits for something, such as a platform (`MOVERESULT_WAITING`).
    public static let waiting = BotMoveResultFlags(rawValue: 4)

    /// The movement AI set the view itself (`MOVERESULT_MOVEMENTVIEWSET`).
    public static let movementViewSet = BotMoveResultFlags(rawValue: 8)

    /// The bot uses a weapon to move (`MOVERESULT_MOVEMENTWEAPON`).
    public static let movementWeapon = BotMoveResultFlags(rawValue: 16)

    /// The bot stands on an obstacle (`MOVERESULT_ONTOPOFOBSTACLE`).
    public static let onTopOfObstacle = BotMoveResultFlags(rawValue: 32)

    /// The bot stands on a `func_bobbing` (`MOVERESULT_ONTOPOF_FUNCBOB`).
    public static let onTopOfBobbing = BotMoveResultFlags(rawValue: 64)

    /// The bot stands on a `func_plat` (`MOVERESULT_ONTOPOF_ELEVATOR`).
    public static let onTopOfElevator = BotMoveResultFlags(rawValue: 128)

    /// An avoid spot blocks the bot (`MOVERESULT_BLOCKEDBYAVOIDSPOT`).
    public static let blockedByAvoidSpot = BotMoveResultFlags(rawValue: 256)
}

/// Why a bot's movement stopped (`RESULTTYPE_*`, `be_ai_move.h`).
///
/// ```swift
/// if result.type.contains(.inSolidArea) { try resetMoveState(state.moveState) }
/// ```
public struct BotMoveResultType: OptionSet, Sendable, Hashable {
    /// The bits as the result holds them.
    public let rawValue: Int32

    /// Creates a type from its bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// The elevator is up (`RESULTTYPE_ELEVATORUP`).
    public static let elevatorUp = BotMoveResultType(rawValue: 1)

    /// The bot waits for a `func_bobbing` to come (`RESULTTYPE_WAITFORFUNCBOBBING`).
    public static let waitingForBobbing = BotMoveResultType(rawValue: 2)

    /// Something is in the grappling hook's way (`RESULTTYPE_BADGRAPPLEPATH`).
    public static let badGrapplePath = BotMoveResultType(rawValue: 4)

    /// The bot is stuck in a solid area (`RESULTTYPE_INSOLIDAREA`).
    public static let inSolidArea = BotMoveResultType(rawValue: 8)
}

/// How a bot avoids a spot (`AVOID_*`, `be_ai_move.h`).
///
/// ```swift
/// try addAvoidSpot(state.moveState, origin: mine, radius: 160, kind: .always)
/// ```
public enum BotAvoidSpotKind: Int32, Sendable, CaseIterable {
    /// Clear every avoid spot (`AVOID_CLEAR`).
    case clear = 0

    /// Always avoid the spot (`AVOID_ALWAYS`).
    case always = 1

    /// Avoid the spot, but never let it block the way completely (`AVOID_DONTBLOCK`).
    case dontBlock = 2
}
