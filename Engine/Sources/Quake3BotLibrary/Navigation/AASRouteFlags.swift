// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/be_aas.h (`TFL_*`, `RSE_*`, `ALTROUTEGOAL_*`, `aas_predictroute_t`, `aas_altroutegoal_t`)

public import Quake3Foundation

/// The ways of travelling a route may use, and the contents it may pass through (`TFL_*`, `be_aas.h`).
///
/// The game asks for routes with a set of these: a reachability whose travel type's flag
/// (``AASWorld/travelFlag(forType:)``) or whose destination's contents flags
/// (``AASWorld/contentsTravelFlags(ofArea:)``) are outside the set is never used. The raw value is id's bits, which
/// the game passes through its system calls.
///
/// ```swift
/// let time = world.travelTime(fromArea: area, origin: origin, toArea: goal, flags: .default, engine: engine)
/// ```
public struct AASRouteFlags: OptionSet, Sendable, Hashable {
    /// The bits as the game passes them.
    public let rawValue: Int32

    /// Creates a set from id's bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// Travel that is not possible for now (`TFL_INVALID`).
    public static let invalid = AASRouteFlags(rawValue: 0x1)

    /// Walking (`TFL_WALK`).
    public static let walk = AASRouteFlags(rawValue: 0x2)

    /// Crouching (`TFL_CROUCH`).
    public static let crouch = AASRouteFlags(rawValue: 0x4)

    /// Jumping onto a barrier (`TFL_BARRIERJUMP`).
    public static let barrierJump = AASRouteFlags(rawValue: 0x8)

    /// Jumping (`TFL_JUMP`).
    public static let jump = AASRouteFlags(rawValue: 0x10)

    /// Climbing a ladder (`TFL_LADDER`).
    public static let ladder = AASRouteFlags(rawValue: 0x20)

    /// Walking off a ledge (`TFL_WALKOFFLEDGE`).
    public static let walkOffLedge = AASRouteFlags(rawValue: 0x80)

    /// Swimming (`TFL_SWIM`).
    public static let swim = AASRouteFlags(rawValue: 0x100)

    /// Jumping out of the water (`TFL_WATERJUMP`).
    public static let waterJump = AASRouteFlags(rawValue: 0x200)

    /// Teleporting (`TFL_TELEPORT`).
    public static let teleport = AASRouteFlags(rawValue: 0x400)

    /// Riding an elevator (`TFL_ELEVATOR`).
    public static let elevator = AASRouteFlags(rawValue: 0x800)

    /// Rocket jumping (`TFL_ROCKETJUMP`).
    public static let rocketJump = AASRouteFlags(rawValue: 0x1000)

    /// BFG jumping (`TFL_BFGJUMP`).
    public static let bfgJump = AASRouteFlags(rawValue: 0x2000)

    /// The grappling hook (`TFL_GRAPPLEHOOK`).
    public static let grappleHook = AASRouteFlags(rawValue: 0x4000)

    /// A double jump (`TFL_DOUBLEJUMP`).
    public static let doubleJump = AASRouteFlags(rawValue: 0x8000)

    /// A ramp jump (`TFL_RAMPJUMP`).
    public static let rampJump = AASRouteFlags(rawValue: 0x1_0000)

    /// A strafe jump (`TFL_STRAFEJUMP`).
    public static let strafeJump = AASRouteFlags(rawValue: 0x2_0000)

    /// A jump pad (`TFL_JUMPPAD`).
    public static let jumpPad = AASRouteFlags(rawValue: 0x4_0000)

    /// Through air (`TFL_AIR`).
    public static let air = AASRouteFlags(rawValue: 0x8_0000)

    /// Through water (`TFL_WATER`).
    public static let water = AASRouteFlags(rawValue: 0x10_0000)

    /// Through slime (`TFL_SLIME`).
    public static let slime = AASRouteFlags(rawValue: 0x20_0000)

    /// Through lava (`TFL_LAVA`).
    public static let lava = AASRouteFlags(rawValue: 0x40_0000)

    /// Through an area marked do-not-enter (`TFL_DONOTENTER`).
    public static let doNotEnter = AASRouteFlags(rawValue: 0x80_0000)

    /// Riding a bobbing platform (`TFL_FUNCBOB`).
    public static let functionBob = AASRouteFlags(rawValue: 0x100_0000)

    /// Flight (`TFL_FLIGHT`).
    public static let flight = AASRouteFlags(rawValue: 0x200_0000)

    /// Over a bridge (`TFL_BRIDGE`).
    public static let bridge = AASRouteFlags(rawValue: 0x400_0000)

    /// Through an area closed to the first team (`TFL_NOTTEAM1`).
    public static let notTeam1 = AASRouteFlags(rawValue: 0x800_0000)

    /// Through an area closed to the second team (`TFL_NOTTEAM2`).
    public static let notTeam2 = AASRouteFlags(rawValue: 0x1000_0000)

    /// The travel a bot uses unless told otherwise (`TFL_DEFAULT`): walking, crouching, barrier jumps, jumps,
    /// ladders, ledges, swimming, water jumps, teleporters, elevators, air, water, jump pads and bobbing platforms.
    public static let `default`: AASRouteFlags = [
        .walk, .crouch, .barrierJump, .jump, .ladder, .walkOffLedge, .swim, .waterJump, .teleport, .elevator, .air,
        .water, .jumpPad, .functionBob,
    ]
}

/// Why a route prediction stopped, and the events it may stop on (`RSE_*`, `be_aas.h`).
///
/// ``AASWorld/predictRoute(fromArea:origin:toArea:flags:maximumAreas:maximumTime:stopEvents:stopContents:stopFlags:stopArea:engine:)``
/// takes a set of events to stop on and gives the one it stopped on, or none.
///
/// ```swift
/// if route.stopEvent.contains(.enterContents) { avoidLava() }
/// ```
public struct AASRouteStopEvents: OptionSet, Sendable, Hashable {
    /// The bits as the game passes them.
    public let rawValue: Int32

    /// Creates a set from id's bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// There is no route to the goal (`RSE_NOROUTE`).
    public static let noRoute = AASRouteStopEvents(rawValue: 1)

    /// The route uses one of the given ways of travelling (`RSE_USETRAVELTYPE`).
    public static let useTravelType = AASRouteStopEvents(rawValue: 2)

    /// The route enters one of the given contents (`RSE_ENTERCONTENTS`).
    public static let enterContents = AASRouteStopEvents(rawValue: 4)

    /// The route enters the given area (`RSE_ENTERAREA`).
    public static let enterArea = AASRouteStopEvents(rawValue: 8)
}

/// Where a route prediction ended and why (`aas_predictroute_t`, `be_aas.h`).
///
/// ```swift
/// let (reached, route) = world.predictRoute(fromArea: area, origin: origin, toArea: goal, flags: .default,
///     maximumAreas: 0, maximumTime: 0, stopEvents: [.enterContents], stopContents: .lava, stopFlags: [],
///     stopArea: 0, engine: engine)
/// ```
public struct AASPredictedRoute: Sendable, Equatable {
    /// The position at the end of the prediction (`endpos`).
    public var endPosition: Vector3

    /// The area at the end of the prediction (`endarea`).
    public var endArea: Int32

    /// The event that stopped the prediction, empty when none did (`stopevent`).
    public var stopEvent: AASRouteStopEvents

    /// The contents of the area at the end (`endcontents`).
    public var endContents: AASAreaContents

    /// The travel flags at the end (`endtravelflags`).
    public var endTravelFlags: AASRouteFlags

    /// The number of areas predicted ahead (`numareas`), which id's library never sets: always 0.
    public var areaCount: Int32 = 0

    /// The time predicted ahead, in hundredths of a second (`time`).
    public var time: Int32
}

/// Which areas may be the goals of alternative routes (`ALTROUTEGOAL_*`, `be_aas.h`).
///
/// ```swift
/// let goals = world.alternativeRouteGoals(..., kinds: [.clusterPortals], engine: engine)
/// ```
public struct AASAlternativeRouteKinds: OptionSet, Sendable, Hashable {
    /// The bits as the game passes them.
    public let rawValue: Int32

    /// Creates a set from id's bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// Every area (`ALTROUTEGOAL_ALL`).
    public static let all = AASAlternativeRouteKinds(rawValue: 1)

    /// Areas that are cluster portals (`ALTROUTEGOAL_CLUSTERPORTALS`).
    public static let clusterPortals = AASAlternativeRouteKinds(rawValue: 2)

    /// Areas that are view portals (`ALTROUTEGOAL_VIEWPORTALS`).
    public static let viewPortals = AASAlternativeRouteKinds(rawValue: 4)
}

/// A goal off the shortest route, through which a bot can take another way (`aas_altroutegoal_t`, `be_aas.h`).
///
/// ```swift
/// for goal in goals where goal.extraTravelTime < 300 { consider(goal.area) }
/// ```
public struct AASAlternativeRouteGoal: Sendable, Equatable {
    /// The goal's point: its area's centre (`origin`).
    public var origin: Vector3

    /// The goal's area (`areanum`).
    public var area: Int32

    /// The travel time from the start to the goal, in hundredths of a second (`starttraveltime`).
    public var startTravelTime: UInt16

    /// The travel time from the goal to the route's end (`goaltraveltime`).
    public var goalTravelTime: UInt16

    /// How much longer the route through this goal is than the shortest (`extratraveltime`), kept in 16 bits as
    /// id's structure does.
    public var extraTravelTime: UInt16
}
