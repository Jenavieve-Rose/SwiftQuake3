// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_move.c (`bot_movestate_t`, `botmovestates`, `modeltypes`, `MODELTYPE_*`,
// `AVOIDREACH_*`, `PREDICTIONTIME_*`, `BotMoveStateFromHandle`), game/be_ai_move.h (`bot_avoidspot_t`,
// `MAX_AVOIDREACH`, `MAX_AVOIDSPOTS`, `AVOID_*`)

public import Quake3Foundation

/// The movement AI's state: each bot's move state and the kind of mover each brush model of the map is.
///
/// The game allocates a move state for each bot (``BotLibrary/allocateMoveState()``), gives it the bot's origin,
/// velocity and view each frame (``BotLibrary/initializeMoveState(_:_:world:)``), and asks it to move towards a
/// goal (``BotLibrary/moveToGoal(_:goal:travelFlags:world:)``), which picks a reachability out of the bot's area
/// and presses the bot's keys through the elementary actions. id kept it in globals of `be_ai_move.c`.
///
/// ```swift
/// let state = library.allocateMoveState()
/// library.initializeMoveState(state, initial, world: world)
/// let result = library.moveToGoal(state, goal: goal, travelFlags: flags, world: world)
/// ```
public struct BotMovementSystem: Sendable {
    /// The most move states at once, one for each client (`MAX_CLIENTS`).
    public static let maximumStates = 64

    /// The number of brush models whose kind is kept (`MAX_MODELS`).
    public static let modelCount = 256

    /// The move states by handle; index 0 is never used (`botmovestates`).
    var states = [BotMoveState?](repeating: nil, count: maximumStates + 1)

    /// The kind of mover each brush model is, from the map's entities (`modeltypes`); one more entry than id's
    /// array, which `BotSetBrushModelTypes` could write one past.
    public var modelKinds = [BotModelKind](repeating: .other, count: modelCount + 1)

    /// Creates a movement AI with no states.
    public init() {}

    /// Returns the state a handle names, printing id's fatal message when there is none
    /// (`BotMoveStateFromHandle`).
    ///
    /// - Parameters:
    ///   - handle: The handle, 1 to ``maximumStates``.
    ///   - print: Prints a message.
    /// - Returns: The state, or `nil` for a handle out of range or not allocated.
    func state(_ handle: Int32, print: (BotPrintKind, String) -> Void) -> BotMoveState? {
        guard handle > 0 && handle <= Int32(Self.maximumStates) else {
            print(.fatal, "move state handle \(handle) out of range\n")
            return nil
        }
        guard let state = states[Int(handle)] else {
            print(.fatal, "invalid move state \(handle)\n")
            return nil
        }
        return state
    }

    /// Returns the kind of a model number, `.other` for one out of range.
    ///
    /// - Parameter model: The brush model's number.
    /// - Returns: Its kind.
    func kind(of model: Int32) -> BotModelKind {
        modelKinds.indices.contains(Int(model)) ? modelKinds[Int(model)] : .other
    }
}

/// The kind of mover a brush model is (`MODELTYPE_*`).
public enum BotModelKind: Int32, Sendable {
    /// Not a mover the bots know.
    case other = 0

    /// A `func_plat`, an elevator (`MODELTYPE_FUNC_PLAT`).
    case plat = 1

    /// A `func_bobbing` (`MODELTYPE_FUNC_BOB`).
    case bobbing = 2

    /// A `func_door` (`MODELTYPE_FUNC_DOOR`).
    case door = 3

    /// A `func_static` (`MODELTYPE_FUNC_STATIC`).
    case staticModel = 4
}

/// A spot a bot keeps away from, such as a grenade about to go off (`bot_avoidspot_t`).
public struct BotAvoidSpot: Sendable, Equatable {
    /// Where it is (`origin`).
    public var origin = Vector3.zero

    /// How far to keep away (`radius`).
    public var radius: Float = 0

    /// How hard to avoid it (`type`), as a raw value of ``BotAvoidSpotKind``.
    public var kind: Int32 = 0

    /// Creates a spot.
    ///
    /// - Parameters:
    ///   - origin: Where it is.
    ///   - radius: How far to keep away.
    ///   - kind: How hard to avoid it.
    public init(origin: Vector3 = .zero, radius: Float = 0, kind: Int32 = 0) {
        self.origin = origin
        self.radius = radius
        self.kind = kind
    }
}

/// One bot's movement: where it is, how it got there and what it is doing (`bot_movestate_t`).
///
/// The game refreshes the first fields every frame through ``BotLibrary/initializeMoveState(_:_:world:)``; the
/// rest is the movement AI's memory between frames.
public struct BotMoveState: Sendable, Equatable {
    /// The most reachabilities avoided at once (`MAX_AVOIDREACH`).
    public static let maximumAvoidReachabilities = 1

    /// The most spots avoided at once (`MAX_AVOIDSPOTS`).
    public static let maximumAvoidSpots = 32

    /// The bot's origin (`origin`).
    public var origin = Vector3.zero

    /// The bot's velocity (`velocity`).
    public var velocity = Vector3.zero

    /// The bot's eye above its origin (`viewoffset`).
    public var viewOffset = Vector3.zero

    /// The bot's entity (`entitynum`).
    public var entity: Int32 = 0

    /// The bot's client (`client`).
    public var client: Int32 = 0

    /// The seconds between the bot's thinks (`thinktime`).
    public var thinkTime: Float = 0

    /// The bot's presence: standing or crouching (`presencetype`).
    public var presence: Int32 = 0

    /// The bot's view angles (`viewangles`).
    public var viewAngles = Vector3.zero

    /// The area the bot is in (`areanum`).
    public var area: Int32 = 0

    /// The area the bot was in at its last reachability choice (`lastareanum`).
    public var lastArea: Int32 = 0

    /// The goal area of the last move (`lastgoalareanum`).
    public var lastGoalArea: Int32 = 0

    /// The reachability the bot is using, 0 for none (`lastreachnum`).
    public var lastReachability: Int32 = 0

    /// The bot's origin at the end of the last move (`lastorigin`).
    public var lastOrigin = Vector3.zero

    /// The area the bot was in when it chose its reachability (`reachareanum`).
    public var reachabilityArea: Int32 = 0

    /// The movement flags (`moveflags`).
    public var flags = BotMovementFlags()

    /// The reachability the bot jumped for, 0 when it hasn't jumped (`jumpreach`).
    public var jumpReachability: Int32 = 0

    /// The last library time the grapple was seen (`grapplevisible_time`).
    public var grappleVisibleTime: Float = 0

    /// The distance to the grapple's end last frame (`lastgrappledist`).
    public var lastGrappleDistance: Float = 0

    /// The library time until which the bot keeps its reachability (`reachability_time`).
    public var reachabilityTime: Float = 0

    /// The reachabilities avoided (`avoidreach`).
    public var avoidReachabilities = [Int32](repeating: 0, count: maximumAvoidReachabilities)

    /// The library times until which each is avoided (`avoidreachtimes`).
    public var avoidReachabilityTimes = [Float](repeating: 0, count: maximumAvoidReachabilities)

    /// The times each was tried (`avoidreachtries`).
    public var avoidReachabilityTries = [Int32](repeating: 0, count: maximumAvoidReachabilities)

    /// The spots storage; only the first ``avoidSpotCount`` are in use, but the rest keep their old values
    /// (`avoidspots`).
    public var avoidSpots = [BotAvoidSpot](repeating: BotAvoidSpot(), count: maximumAvoidSpots)

    /// The number of spots avoided (`numavoidspots`).
    public var avoidSpotCount = 0

    /// Creates a cleared state, as `GetClearedMemory` and `BotResetMoveState` leave one.
    public init() {}

    /// The spots in use.
    var activeAvoidSpots: ArraySlice<BotAvoidSpot> { avoidSpots[0..<avoidSpotCount] }
}
