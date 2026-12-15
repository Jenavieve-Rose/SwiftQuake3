// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
public import Quake3Networking

/// One of the native game module's entities (`gentity_t`, `g_local.h`).
///
/// ``NativeGame`` keeps 1,024 of them, the first 64 for clients. The server reads ``state`` and ``shared`` through
/// ``GameState``; the rest is the game's own. Where id keeps a pointer to another entity, this keeps its number,
/// and where id keeps a function pointer, an enum names the function, which ``NativeGame`` runs.
///
/// ```swift
/// var entity = GameEntity()
/// entity.classname = "bodyque"
/// entity.neverFree = true
/// ```
public struct GameEntity: Sendable {
    /// What clients are told about it (`s`).
    public var state = EntityState()

    /// What the server keeps of it for collision and for choosing who sees it (`r`).
    public var shared = SharedEntity()

    /// The number of its client, for the first entities, or `nil` (`client`).
    public var client: Int?

    /// A Boolean value that indicates whether the entity exists (`inuse`).
    public var isInUse = false

    /// What kind of entity it is, as the map names it (`classname`).
    public var classname: String?

    /// The map's flags for it (`spawnflags`).
    public var spawnFlags: Int32 = 0

    /// A Boolean value that indicates whether freeing it only unlinks it, as for the bodies (`neverFree`).
    public var neverFree = false

    /// The game's flags for it, `FL_*` (`flags`).
    public var flags: Int32 = 0

    /// Its model's name: a path, or a star and an inline model's number (`model`).
    public var model: String?

    /// A second model's name (`model2`).
    public var model2: String?

    /// The level time at which it was freed (`freetime`).
    public var freeTime: Int32 = 0

    /// The level time of its last event, which is cleared after `EVENT_VALID_MSEC` (`eventTime`).
    public var eventTime: Int32 = 0

    /// A Boolean value that indicates whether it is freed once its event is cleared (`freeAfterEvent`).
    public var freeAfterEvent = false

    /// A Boolean value that indicates whether it is unlinked once its event is cleared (`unlinkAfterEvent`).
    public var unlinkAfterEvent = false

    /// A Boolean value that indicates whether movers push it and it falls (`physicsObject`).
    public var isPhysicsObject = false

    /// How much of its speed it keeps when it bounces, from 0 to 1 (`physicsBounce`).
    public var physicsBounce: Float = 0

    /// What stops it when it moves (`clipmask`).
    public var clipMask: Int32 = 0

    /// Where a mover is between its two positions (`moverState`).
    public var moverState = MoverState.atFirstPosition

    /// The sound a mover plays when it reaches its first position (`soundPos1`).
    public var soundAtFirstPosition: Int32 = 0

    /// The sound a mover plays as it leaves its first position (`sound1to2`).
    public var soundFirstToSecond: Int32 = 0

    /// The sound a mover plays as it leaves its second position (`sound2to1`).
    public var soundSecondToFirst: Int32 = 0

    /// The sound a mover plays when it reaches its second position (`soundPos2`).
    public var soundAtSecondPosition: Int32 = 0

    /// The sound a mover plays while it moves (`soundLoop`).
    public var soundLoop: Int32 = 0

    /// The entity that made it, such as a missile's shooter (`parent`).
    public var parent: Int?

    /// The next corner of a train's path (`nextTrain`).
    public var nextTrain: Int?

    /// The last corner of a train's path (`prevTrain`).
    public var previousTrain: Int?

    /// A mover's first position (`pos1`).
    public var firstPosition = Vector3()

    /// A mover's second position (`pos2`).
    public var secondPosition = Vector3()

    /// The text it shows when used (`message`).
    public var message: String?

    /// A time it keeps, such as when a body started to sink (`timestamp`).
    public var timestamp: Int32 = 0

    /// The map's angle for it: −1 is up and −2 down (`angle`).
    public var angle: Float = 0

    /// The name of the entities it uses (`target`).
    public var target: String?

    /// Its own name, which other entities target (`targetname`).
    public var targetName: String?

    /// The name of the group of movers or items it belongs to (`team`).
    public var team: String?

    /// The shader a `target_remap`-style entity replaces (`targetShaderName`).
    public var targetShaderName: String?

    /// The shader that replaces it (`targetShaderNewName`).
    public var targetShaderNewName: String?

    /// The entity it aims at or follows (`target_ent`).
    public var targetEntity: Int?

    /// Its speed in units a second (`speed`).
    public var speed: Float = 0

    /// The direction it moves or pushes in (`movedir`).
    public var moveDirection = Vector3()

    /// The level time of its next think, or 0 for none (`nextthink`).
    public var nextThink: Int32 = 0

    /// What it does when its think time comes (`think`).
    public var think: ThinkAction?

    /// What it does when it, a mover, reaches an end (`reached`).
    public var reached: ReachedAction?

    /// What it does when it, a mover, is blocked (`blocked`).
    public var blocked: BlockedAction?

    /// What it does when something touches it (`touch`).
    public var touch: TouchAction?

    /// What it does when it is used (`use`).
    public var use: UseAction?

    /// What it does when it is hurt (`pain`).
    public var pain: PainAction?

    /// What it does when it dies (`die`).
    public var die: DieAction?

    /// The level time before which its pain sound doesn't play again (`pain_debounce_time`).
    public var painDebounceTime: Int32 = 0

    /// The level time before which a wind tunnel's sound doesn't play again (`fly_sound_debounce_time`).
    public var flySoundDebounceTime: Int32 = 0

    /// The level time it last moved (`last_move_time`).
    public var lastMoveTime: Int32 = 0

    /// Its health (`health`).
    public var health: Int32 = 0

    /// A Boolean value that indicates whether it can be hurt (`takedamage`).
    public var takesDamage = false

    /// The damage it does (`damage`).
    public var damage: Int32 = 0

    /// The damage its blast does (`splashDamage`).
    public var splashDamage: Int32 = 0

    /// How far its blast reaches (`splashRadius`).
    public var splashRadius: Int32 = 0

    /// How its hit kills, `MOD_*` (`methodOfDeath`).
    public var methodOfDeath: Int32 = 0

    /// How its blast kills (`splashMethodOfDeath`).
    public var splashMethodOfDeath: Int32 = 0

    /// A count it keeps, such as an item's amount (`count`).
    public var count: Int32 = 0

    /// The next entity in a list the game makes as it goes (`chain`).
    public var chain: Int?

    /// The entity it is after (`enemy`).
    public var enemy: Int?

    /// The entity that set it going (`activator`).
    public var activator: Int?

    /// The next entity of its team (`teamchain`).
    public var teamChain: Int?

    /// The first entity of its team (`teammaster`).
    public var teamMaster: Int?

    /// What it is in (`watertype`).
    public var waterType: Int32 = 0

    /// How deep it is in, from 0 to 3 (`waterlevel`).
    public var waterLevel: Int32 = 0

    /// The sound it plays (`noise_index`).
    public var noiseIndex: Int32 = 0

    /// A time in seconds it waits (`wait`).
    public var wait: Float = 0

    /// A random part of that time, in seconds (`random`).
    public var random: Float = 0

    /// The index of its item in the item list (`item`).
    public var item: Int?

    /// Creates an entity that isn't in use, every field zero as id's `memset` leaves it.
    public init() {}
}

/// What the server keeps of an entity for collision and for choosing who sees it (`entityShared_t`, `g_public.h`).
///
/// ``GameEntity/shared`` holds one; the server reads and writes it through ``GameState``.
///
/// ```swift
/// entity.shared.contents = Int32(bitPattern: ContentFlags.solid.rawValue)
/// entity.shared.maximums = Vector3(15, 15, 32)
/// ```
public struct SharedEntity: Equatable, Sendable {
    /// A Boolean value that indicates whether it is in the world (`linked`).
    public var isLinked = false

    /// How often it was put there (`linkcount`).
    public var linkCount: Int32 = 0

    /// What the server does differently for it (`svFlags`).
    public var serverFlags = ServerEntityFlags()

    /// The client, or the clients as bits, that some flags are about (`singleClient`).
    public var singleClient: Int32 = 0

    /// A Boolean value that indicates whether its shape is an inline model of the map (`bmodel`).
    public var isMapModel = false

    /// The lowest corner of its box, seen from its origin (`mins`).
    public var minimums = Vector3()

    /// The highest corner (`maxs`).
    public var maximums = Vector3()

    /// What it is made of, as `ContentFlags` bits (`contents`).
    public var contents: Int32 = 0

    /// The lowest corner of the space it takes up in the world (`absmin`).
    public var worldMinimums = Vector3()

    /// The highest corner (`absmax`).
    public var worldMaximums = Vector3()

    /// Where it is for collision (`currentOrigin`).
    public var origin = Vector3()

    /// How it is turned for collision (`currentAngles`).
    public var angles = Vector3()

    /// The entity that fired it or owns it, whose traces pass it (`ownerNum`).
    public var owner: Int32 = 0

    /// Creates the shared part of an entity that isn't in the world.
    public init() {}
}
