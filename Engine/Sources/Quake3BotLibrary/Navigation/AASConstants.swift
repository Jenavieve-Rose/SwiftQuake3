// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/aasfile.h (`PRESENCE_*`, `TRAVEL_*`, `TRAVELFLAG_*`, `FACE_*`, `AREACONTENTS_*`, `AREA_*`),
// botlib/be_aas_sample.c (`AAS_PresenceTypeBoundingBox`)

import Quake3Foundation

/// The ways a player can be present in an area: standing, crouching, or neither (`PRESENCE_*`, `aasfile.h`).
///
/// An area's settings (``AASAreaSettings/presence``) say which ways fit in it, and a trace through the areas
/// (``AASWorld/traceClientBox(from:to:presence:passEntity:engine:)``) stops at the first area that has none of the
/// ways it is asked about. Each way has the box of ``boundingBox``.
///
/// ```swift
/// let trace = world.traceClientBox(from: start, to: end, presence: .normal, passEntity: -1, engine: engine)
/// ```
public struct AASPresence: OptionSet, Sendable, Hashable {
    /// The bits as the file stores them.
    public let rawValue: Int32

    /// Creates a set from the file's bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// No player fits (`PRESENCE_NONE`).
    public static let none = AASPresence(rawValue: 1)

    /// A standing player fits (`PRESENCE_NORMAL`).
    public static let normal = AASPresence(rawValue: 2)

    /// A crouching player fits (`PRESENCE_CROUCH`).
    public static let crouch = AASPresence(rawValue: 4)
}

/// How a bot gets from one area to the next along a reachability (`TRAVEL_*`, `aasfile.h`).
///
/// A reachability's ``AASReachability/travelType`` keeps one of these in its low 24 bits and
/// ``AASTravelFlags`` above them.
///
/// ```swift
/// let isJumpPad = world.file.reachabilities[index].travel == .jumpPad
/// ```
public enum AASTravel: Int32, Sendable, CaseIterable {
    /// Travel that is not possible for now (`TRAVEL_INVALID`).
    case invalid = 1

    /// Walking (`TRAVEL_WALK`).
    case walk = 2

    /// Crouching (`TRAVEL_CROUCH`).
    case crouch = 3

    /// Jumping onto a barrier (`TRAVEL_BARRIERJUMP`).
    case barrierJump = 4

    /// Jumping (`TRAVEL_JUMP`).
    case jump = 5

    /// Climbing a ladder (`TRAVEL_LADDER`).
    case ladder = 6

    /// Walking off a ledge (`TRAVEL_WALKOFFLEDGE`).
    case walkOffLedge = 7

    /// Swimming (`TRAVEL_SWIM`).
    case swim = 8

    /// Jumping out of the water (`TRAVEL_WATERJUMP`).
    case waterJump = 9

    /// Teleporting (`TRAVEL_TELEPORT`).
    case teleport = 10

    /// Riding an elevator (`TRAVEL_ELEVATOR`).
    case elevator = 11

    /// Rocket jumping (`TRAVEL_ROCKETJUMP`).
    case rocketJump = 12

    /// BFG jumping (`TRAVEL_BFGJUMP`).
    case bfgJump = 13

    /// Swinging on the grappling hook (`TRAVEL_GRAPPLEHOOK`).
    case grappleHook = 14

    /// A double jump (`TRAVEL_DOUBLEJUMP`).
    case doubleJump = 15

    /// A ramp jump (`TRAVEL_RAMPJUMP`).
    case rampJump = 16

    /// A strafe jump (`TRAVEL_STRAFEJUMP`).
    case strafeJump = 17

    /// A jump pad (`TRAVEL_JUMPPAD`).
    case jumpPad = 18

    /// Riding a bobbing platform (`TRAVEL_FUNCBOB`).
    case functionBob = 19

    /// The bits of a travel type that hold the travel itself (`TRAVELTYPE_MASK`).
    public static let mask: Int32 = 0xFF_FFFF
}

/// The teams a reachability is closed to, in the bits of a travel type above ``AASTravel/mask``
/// (`TRAVELFLAG_*`, `aasfile.h`).
///
/// Routing skips a way whose flags close it to the team of the bot it routes for.
///
/// ```swift
/// let isClosedToRed = reachability.travelFlags.contains(.notTeam1)
/// ```
public struct AASTravelFlags: OptionSet, Sendable, Hashable {
    /// The bits as the travel type holds them.
    public let rawValue: Int32

    /// Creates a set from a travel type's bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// The first team can't use it (`TRAVELFLAG_NOTTEAM1`).
    public static let notTeam1 = AASTravelFlags(rawValue: 1 << 24)

    /// The second team can't use it (`TRAVELFLAG_NOTTEAM2`).
    public static let notTeam2 = AASTravelFlags(rawValue: 2 << 24)
}

/// What a face of an area is (`FACE_*`, `aasfile.h`).
///
/// The compiler sets them; the sampling code looks for ``ground`` faces to stand on.
///
/// ```swift
/// let isFloor = world.file.faces[Int(face)].flags.contains(.ground)
/// ```
public struct AASFaceFlags: OptionSet, Sendable, Hashable {
    /// The bits as the file stores them.
    public let rawValue: Int32

    /// Creates a set from the file's bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// The other side is solid (`FACE_SOLID`).
    public static let solid = AASFaceFlags(rawValue: 1)

    /// The face is a ladder (`FACE_LADDER`).
    public static let ladder = AASFaceFlags(rawValue: 2)

    /// A player can stand on it (`FACE_GROUND`).
    public static let ground = AASFaceFlags(rawValue: 4)

    /// A gap in the ground (`FACE_GAP`).
    public static let gap = AASFaceFlags(rawValue: 8)

    /// It separates two areas with liquid (`FACE_LIQUID`).
    public static let liquid = AASFaceFlags(rawValue: 16)

    /// It separates liquid and air (`FACE_LIQUIDSURFACE`).
    public static let liquidSurface = AASFaceFlags(rawValue: 32)

    /// It can be walked over while a bridge is closed (`FACE_BRIDGE`).
    public static let bridge = AASFaceFlags(rawValue: 64)
}

/// What fills an area or happens in it (`AREACONTENTS_*`, `aasfile.h`).
///
/// The top eight bits hold the number of the mover model an area belongs to (``modelNumber``).
///
/// ```swift
/// let isWater = world.file.areaSettings[Int(area)].contents.contains(.water)
/// ```
public struct AASAreaContents: OptionSet, Sendable, Hashable {
    /// The bits as the file stores them.
    public let rawValue: Int32

    /// Creates a set from the file's bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// Water (`AREACONTENTS_WATER`).
    public static let water = AASAreaContents(rawValue: 1)

    /// Lava (`AREACONTENTS_LAVA`).
    public static let lava = AASAreaContents(rawValue: 2)

    /// Slime (`AREACONTENTS_SLIME`).
    public static let slime = AASAreaContents(rawValue: 4)

    /// A portal between clusters (`AREACONTENTS_CLUSTERPORTAL`).
    public static let clusterPortal = AASAreaContents(rawValue: 8)

    /// A teleporter's portal (`AREACONTENTS_TELEPORTAL`).
    public static let teleportal = AASAreaContents(rawValue: 16)

    /// A portal for routing (`AREACONTENTS_ROUTEPORTAL`).
    public static let routePortal = AASAreaContents(rawValue: 32)

    /// A teleporter (`AREACONTENTS_TELEPORTER`).
    public static let teleporter = AASAreaContents(rawValue: 64)

    /// A jump pad (`AREACONTENTS_JUMPPAD`).
    public static let jumpPad = AASAreaContents(rawValue: 128)

    /// A place bots must not enter (`AREACONTENTS_DONOTENTER`).
    public static let doNotEnter = AASAreaContents(rawValue: 256)

    /// A portal the view passes through (`AREACONTENTS_VIEWPORTAL`).
    public static let viewPortal = AASAreaContents(rawValue: 512)

    /// The inside of a mover (`AREACONTENTS_MOVER`).
    public static let mover = AASAreaContents(rawValue: 1024)

    /// Closed to the first team (`AREACONTENTS_NOTTEAM1`).
    public static let notTeam1 = AASAreaContents(rawValue: 2048)

    /// Closed to the second team (`AREACONTENTS_NOTTEAM2`).
    public static let notTeam2 = AASAreaContents(rawValue: 4096)

    /// The number of the mover model the area belongs to, from the top eight bits
    /// (`AREACONTENTS_MODELNUMSHIFT`, `AREACONTENTS_MAXMODELNUM`).
    public var modelNumber: Int32 { (rawValue >> 24) & 0xFF }
}

/// What an area holds, for routing (`AREA_*`, `aasfile.h`).
///
/// The compiler sets them; ``disabled`` is the one the game changes while it runs, through routing.
///
/// ```swift
/// let isGrounded = world.file.areaSettings[Int(area)].flags.contains(.grounded)
/// ```
public struct AASAreaFlags: OptionSet, Sendable, Hashable {
    /// The bits as the file stores them.
    public let rawValue: Int32

    /// Creates a set from the file's bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// A bot can stand on its ground (`AREA_GROUNDED`).
    public static let grounded = AASAreaFlags(rawValue: 1)

    /// It has a ladder face (`AREA_LADDER`).
    public static let ladder = AASAreaFlags(rawValue: 2)

    /// It holds liquid (`AREA_LIQUID`).
    public static let liquid = AASAreaFlags(rawValue: 4)

    /// Routing leaves it out for now (`AREA_DISABLED`).
    public static let disabled = AASAreaFlags(rawValue: 8)

    /// It is on top of a bridge (`AREA_BRIDGE`).
    public static let bridge = AASAreaFlags(rawValue: 16)

    /// The area holds an item worth weapon jumping to, or a jump pad (`AREA_WEAPONJUMP`, `be_aas_reach.c`).
    ///
    /// Weapon jump reachabilities may lead only into such areas. The flag is set while reachabilities are made, and
    /// kept in a file written then.
    public static let weaponJump = AASAreaFlags(rawValue: 8192)
}

extension AASPresence {
    /// The box a player has in this way of being present, relative to the origin
    /// (`AAS_PresenceTypeBoundingBox`, `be_aas_sample.c`).
    ///
    /// Standing is -15…15 across and -24…32 high, crouching the same up to 8. id's function prints a fatal message
    /// for anything else and gives the crouching box; ``AASWorld/presenceBoundingBox(_:engine:)`` does the same.
    var boundingBox: (mins: Vector3, maxs: Vector3)? {
        switch self {
        case .normal: (Vector3(-15, -15, -24), Vector3(15, 15, 32))
        case .crouch: (Vector3(-15, -15, -24), Vector3(15, 15, 8))
        default: nil
        }
    }
}
