// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/botlib.h (`bot_entitystate_t`), game/be_aas.h (`aas_entityinfo_t`, `aas_areainfo_t`),
// botlib/be_aas_def.h (`aas_entity_t`)

public import Quake3Foundation

/// What the game tells the library about an entity each frame (`bot_entitystate_t`, `botlib.h`).
///
/// The game fills one from each entity's shared state and hands it to
/// ``AASWorld/updateEntity(_:state:engine:)``, which keeps it in the entity's ``AASEntityInfo`` and links the
/// entity into the areas its box touches.
///
/// ```swift
/// var state = BotEntityState()
/// state.origin = entity.origin
/// state.solid = BotEntityState.solidBox
/// let status = world.updateEntity(number, state: state, engine: engine)
/// ```
public struct BotEntityState: Sendable, Equatable {
    /// The value of ``solid`` for an entity whose box is its ``mins`` and ``maxs`` (`SOLID_BBOX`).
    public static let solidBox: Int32 = 2

    /// The value of ``solid`` for an entity whose box is its model's (`SOLID_BSP`).
    public static let solidModel: Int32 = 3

    /// The entity's type (`ET_*` of the game).
    public var type: Int32 = 0

    /// The entity's flags (`EF_*` of the game).
    public var flags: Int32 = 0

    /// Where the entity is.
    public var origin = Vector3.zero

    /// The model's angles in degrees: pitch, yaw and roll.
    public var angles = Vector3.zero

    /// Where the entity was, for lerping.
    public var oldOrigin = Vector3.zero

    /// The lower corner of the entity's box, relative to its origin.
    public var mins = Vector3.zero

    /// The upper corner of the entity's box, relative to its origin.
    public var maxs = Vector3.zero

    /// The entity the entity stands on.
    public var groundEntity: Int32 = 0

    /// How the entity is solid: 0 for not at all, ``solidBox`` or ``solidModel``.
    public var solid: Int32 = 0

    /// The model, an inline model's number for ``solidModel``.
    public var modelIndex: Int32 = 0

    /// A second model: a weapon or a flag.
    public var modelIndex2: Int32 = 0

    /// The model's frame.
    public var frame: Int32 = 0

    /// The event the entity makes, such as a footstep.
    public var event: Int32 = 0

    /// The event's parameter.
    public var eventParameter: Int32 = 0

    /// The powerups the entity has, as bits.
    public var powerups: Int32 = 0

    /// The weapon the entity holds.
    public var weapon: Int32 = 0

    /// The legs' animation.
    public var legsAnimation: Int32 = 0

    /// The torso's animation.
    public var torsoAnimation: Int32 = 0

    /// Creates a state with every field 0.
    public init() {}
}

/// What the library knows of an entity: the last state the game gave and when (`aas_entityinfo_t`, `be_aas.h`).
///
/// ``AASWorld/updateEntity(_:state:engine:)`` fills it; ``AASWorld/startFrame(time:)`` marks every entity not
/// valid, so that only those the game updates in a frame are ``isValid`` in it.
///
/// ```swift
/// let info = world.entityInfo(number, engine: engine)
/// if info.isValid { track(info.origin) }
/// ```
public struct AASEntityInfo: Sendable, Equatable {
    /// A Boolean value that indicates whether the entity was updated since the last frame started (`valid`).
    public var isValid = false

    /// The entity's type (`type`).
    public var type: Int32 = 0

    /// The entity's flags (`flags`).
    public var flags: Int32 = 0

    /// The library's time of the last update, in seconds (`ltime`).
    public var lastUpdateTime: Float = 0

    /// The time between the last two updates, in seconds (`update_time`).
    public var updateInterval: Float = 0

    /// The entity's number (`number`).
    public var number: Int32 = 0

    /// Where the entity is (`origin`).
    public var origin = Vector3.zero

    /// The model's angles (`angles`).
    public var angles = Vector3.zero

    /// Where the entity was, for lerping (`old_origin`).
    public var oldOrigin = Vector3.zero

    /// Where the entity was before the last update (`lastvisorigin`).
    public var lastVisibleOrigin = Vector3.zero

    /// The lower corner of the entity's box (`mins`).
    public var mins = Vector3.zero

    /// The upper corner of the entity's box (`maxs`).
    public var maxs = Vector3.zero

    /// The entity the entity stands on (`groundent`).
    public var groundEntity: Int32 = 0

    /// How the entity is solid (`solid`).
    public var solid: Int32 = 0

    /// The model (`modelindex`).
    public var modelIndex: Int32 = 0

    /// A second model (`modelindex2`).
    public var modelIndex2: Int32 = 0

    /// The model's frame (`frame`).
    public var frame: Int32 = 0

    /// The event the entity makes (`event`).
    public var event: Int32 = 0

    /// The event's parameter (`eventParm`).
    public var eventParameter: Int32 = 0

    /// The powerups, as bits (`powerups`).
    public var powerups: Int32 = 0

    /// The weapon (`weapon`).
    public var weapon: Int32 = 0

    /// The legs' animation (`legsAnim`).
    public var legsAnimation: Int32 = 0

    /// The torso's animation (`torsoAnim`).
    public var torsoAnimation: Int32 = 0
}

/// An entity as the library keeps it: its information and the areas it is linked into (`aas_entity_t`).
///
/// ```swift
/// let areas = world.linkedAreas(ofEntity: number)
/// ```
public struct AASEntity: Sendable {
    /// What the library knows of the entity (`i`).
    public internal(set) var info = AASEntityInfo()

    /// The first link of the entity's list of areas in ``AASWorld/links``, or `nil` for none (`areas`).
    var firstAreaLink: Int?
}

/// An area's settings and shape, as the library gives them to the game (`aas_areainfo_t`, `be_aas.h`).
///
/// ```swift
/// if let info = world.areaInfo(area, engine: engine), info.contents.contains(.lava) { avoid(area) }
/// ```
public struct AASAreaInfo: Sendable, Equatable {
    /// What fills the area (`contents`).
    public var contents: AASAreaContents

    /// The area's flags (`flags`).
    public var flags: AASAreaFlags

    /// The ways a player can be present in it (`presencetype`).
    public var presence: AASPresence

    /// Its cluster, or minus its portal (`cluster`).
    public var cluster: Int32

    /// The lower corner of the box round it (`mins`).
    public var mins: Vector3

    /// The upper corner of the box round it (`maxs`).
    public var maxs: Vector3

    /// A point in its middle (`center`).
    public var center: Vector3

    /// The size of id's structure in bytes, which `AAS_AreaInfo` returns for an area that exists.
    public static let size: Int32 = 52
}
