// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/be_aas.h (`SE_*`, `aas_clientmove_t`)

public import Quake3Foundation

/// The events that can end a movement prediction (`SE_*`, `be_aas.h`).
///
/// A caller of
/// ``AASWorld/predictClientMovement(entity:origin:presence:isOnGround:velocity:commandMove:commandFrames:maximumFrames:frameTime:stopEvents:stopArea:visualize:engine:)``
/// names the events it wants to stop at; the result's ``AASClientMove/stopEvent`` holds the one that stopped it, or
/// for liquids every liquid entered that was asked for.
///
/// ```swift
/// let events: AASStopEvents = [.enterWater, .enterSlime, .enterLava, .hitGroundDamage, .gap]
/// if move.stopEvent.contains(.enterLava) { avoid(move.endPosition) }
/// ```
public struct AASStopEvents: OptionSet, Sendable, Hashable {
    /// The bits as id's code has them.
    public let rawValue: Int32

    /// Creates a set from id's bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// The player lands on ground it can stand on (`SE_HITGROUND`).
    public static let hitGround = AASStopEvents(rawValue: 1)

    /// The player has no ground under it (`SE_LEAVEGROUND`).
    public static let leaveGround = AASStopEvents(rawValue: 2)

    /// The player's feet go into water (`SE_ENTERWATER`).
    public static let enterWater = AASStopEvents(rawValue: 4)

    /// The player's feet go into slime (`SE_ENTERSLIME`).
    public static let enterSlime = AASStopEvents(rawValue: 8)

    /// The player's feet go into lava (`SE_ENTERLAVA`).
    public static let enterLava = AASStopEvents(rawValue: 16)

    /// The player lands hard enough to be hurt (`SE_HITGROUNDDAMAGE`).
    public static let hitGroundDamage = AASStopEvents(rawValue: 32)

    /// The player is about to walk into a gap deeper than a step (`SE_GAP`).
    public static let gap = AASStopEvents(rawValue: 64)

    /// The player's path crosses a jump pad's area, after the first frame (`SE_TOUCHJUMPPAD`).
    public static let touchJumpPad = AASStopEvents(rawValue: 128)

    /// The player's path crosses a teleporter's area (`SE_TOUCHTELEPORTER`).
    public static let touchTeleporter = AASStopEvents(rawValue: 256)

    /// The player's path enters the area the caller names (`SE_ENTERAREA`).
    public static let enterArea = AASStopEvents(rawValue: 512)

    /// The player lands on ground inside the area the caller names (`SE_HITGROUNDAREA`).
    public static let hitGroundArea = AASStopEvents(rawValue: 1024)

    /// The player's box touches the box the caller gives (`SE_HITBOUNDINGBOX`).
    public static let hitBoundingBox = AASStopEvents(rawValue: 2048)

    /// The player's path crosses a cluster portal (`SE_TOUCHCLUSTERPORTAL`).
    public static let touchClusterPortal = AASStopEvents(rawValue: 4096)
}

/// Where a predicted player ends up and why it stopped (`aas_clientmove_t`, `be_aas.h`).
///
/// ``AASWorld/predictClientMovement(entity:origin:presence:isOnGround:velocity:commandMove:commandFrames:maximumFrames:frameTime:stopEvents:stopArea:visualize:engine:)``
/// and ``AASWorld/clientMovementHitBox(entity:origin:presence:isOnGround:velocity:commandMove:commandFrames:maximumFrames:frameTime:mins:maxs:visualize:engine:)``
/// make one. id's function cleared the structure first and filled only some fields for some events; a field it
/// leaves alone keeps its zero here too: ``trace`` stays zero for a liquid and when nothing stopped the player.
///
/// ```swift
/// let move = world.predictClientMovement(
///     entity: -1, origin: start, presence: .normal, isOnGround: true, velocity: .zero, commandMove: push,
///     commandFrames: 1, maximumFrames: 2, frameTime: 0.1, stopEvents: [.gap], stopArea: 0, visualize: false,
///     engine: engine) ?? AASClientMove()
/// ```
public struct AASClientMove: Sendable, Equatable {
    /// Where the player's origin is at the end (`endpos`).
    public var endPosition = Vector3.zero

    /// The area the player is in at the end, or 0 (`endarea`).
    public var endArea: Int32 = 0

    /// The player's velocity at the end, in units a second (`velocity`).
    ///
    /// When a hard landing stops the prediction, id's code keeps the velocity of a frame instead: units a frame.
    public var velocity = Vector3.zero

    /// The last trace of the player's box through the areas (`trace`).
    public var trace = AASTrace()

    /// The way the player is present at the end (`presencetype`).
    public var presence = AASPresence(rawValue: 0)

    /// What stopped the prediction, empty when it ran out of frames (`stopevent`).
    public var stopEvent: AASStopEvents = []

    /// The contents (`CONTENTS_*`) at the player's feet when a liquid stopped it, otherwise 0 (`endcontents`).
    public var endContents: Int32 = 0

    /// How long the prediction ran, in seconds: the frames times the length of a frame (`time`).
    public var time: Float = 0

    /// The number of whole frames the prediction ran (`frames`).
    public var frames: Int32 = 0

    /// Creates a cleared result, as id's `Com_Memset` left one.
    public init() {}
}
