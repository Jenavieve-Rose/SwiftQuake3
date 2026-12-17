// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_goal.c (`maplocation_t`, `campspot_t`, `levelitem_t`, `bot_goalstate_t`, the globals,
// `IFL_*`, `AVOID_*`, `BotGoalStateFromHandle`)

public import Quake3Foundation

/// The goal AI's state: the item configuration, the level's items, map locations and camp spots, and every bot's
/// goal stack and avoided goals.
///
/// ``BotLibrary/setUpGoals(world:)`` reads the item configuration (`items.c`) when the library is set up. Each
/// map load finds the level's items, locations and camp spots in the map's entities
/// (``BotLibrary/initializeLevelItems(world:)``), and each game frame matches them to the game's item entities
/// (``BotLibrary/updateEntityItems(world:)``). Bots allocate a goal state each
/// (``BotLibrary/allocateGoalState(client:)``), load their item weights into it, and choose long- and short-term
/// goals from the level's items. id kept all of it in globals of `be_ai_goal.c`.
///
/// ```swift
/// let state = library.allocateGoalState(client: 1)
/// _ = library.loadItemWeights(state, file: "bots/sarge_i.c", world: world)
/// let chosen = library.chooseLongTermGoal(state, origin: origin, inventory: inventory, travelFlags: flags,
///     world: world)
/// ```
public struct BotGoalSystem: Sendable {
    /// The most goal states at once, one for each client (`MAX_CLIENTS`).
    public static let maximumStates = 64

    /// The most goals avoided at once by one bot (`MAX_AVOIDGOALS`).
    public static let maximumAvoidGoals = 256

    /// The depth of a bot's goal stack; the bottom entry is never used (`MAX_GOALSTACK`).
    public static let maximumGoalStack = 8

    /// The items the bots know, or `nil` before setup (`itemconfig`).
    public var items: ItemConfiguration?

    /// The level's items in id's list order: the newest first (`levelitems`).
    public var levelItems: [LevelItem] = []

    /// The most level items at once, from the `max_levelitems` variable at the last map load (`levelitemheap`).
    var levelItemCapacity = 0

    /// The number of level items found in the map's entities; dropped items are numbered after it
    /// (`numlevelitems`).
    public var mapItemCount: Int32 = 0

    /// The map's `target_location` entities, the last in the map first (`maplocations`).
    public var locations: [MapLocation] = []

    /// The map's `info_camp` entities outside solid, the last in the map first (`campspots`).
    public var campSpots: [CampSpot] = []

    /// The game type from the `g_gametype` variable at setup, which decides which items count (`g_gametype`).
    public var gameType: Int32 = 0

    /// The goal states by handle; index 0 is never used (`botgoalstates`).
    var states = [BotGoalState?](repeating: nil, count: maximumStates + 1)

    /// Creates a goal AI with nothing loaded.
    public init() {}

    /// Returns the state a handle names, printing id's fatal message when there is none
    /// (`BotGoalStateFromHandle`).
    ///
    /// - Parameters:
    ///   - handle: The handle, 1 to ``maximumStates``.
    ///   - print: Prints a message.
    /// - Returns: The state, or `nil` for a handle out of range or not allocated.
    func state(_ handle: Int32, print: (BotPrintKind, String) -> Void) -> BotGoalState? {
        guard handle > 0 && handle <= Int32(Self.maximumStates) else {
            print(.fatal, "goal state handle \(handle) out of range\n")
            return nil
        }
        guard let state = states[Int(handle)] else {
            print(.fatal, "invalid goal state \(handle)\n")
            return nil
        }
        return state
    }

    /// Returns `true` if a level item counts in the current game type and isn't kept from bots; otherwise,
    /// `false` (the game-type tests of `BotGetLevelItemGoal`, `BotChooseLTGItem` and `BotChooseNBGItem`).
    ///
    /// - Parameters:
    ///   - item: The level item.
    ///   - checkingBots: Whether an item marked `notbot` is left out too.
    /// - Returns: Whether the item is in play.
    func isInPlay(_ item: LevelItem, checkingBots: Bool = true) -> Bool {
        let excluded: LevelItemFlags =
            gameType == 2 ? .notSinglePlayer : gameType >= 3 ? .notTeam : .notFreeForAll
        if item.flags.contains(excluded) { return false }
        return !(checkingBots && item.flags.contains(.notBot))
    }
}

/// One bot's goals: its goal stack and the item goals it avoids for a while (`bot_goalstate_t`).
struct BotGoalState: Sendable {
    /// The bot's item weights, or `nil` before they load (`itemweightconfig`).
    var weights: WeightConfigurationHandle?

    /// For each item of the configuration, the number of the weight with the item's class name, or -1
    /// (`itemweightindex`).
    var weightIndex: [Int32] = []

    /// The client the state belongs to (`client`).
    var client: Int32

    /// The last area with reachabilities the bot was in, used when it stands in one without
    /// (`lastreachabilityarea`).
    var lastReachabilityArea: Int32 = 0

    /// The goal stack; entry 0 is never used and ``top`` is the top's index (`goalstack`).
    var stack = [BotGoal](repeating: BotGoal(), count: BotGoalSystem.maximumGoalStack)

    /// The index of the stack's top goal, 0 when it is empty (`goalstacktop`).
    var top = 0

    /// The numbers of the goals avoided (`avoidgoals`).
    var avoidGoals = [Int32](repeating: 0, count: BotGoalSystem.maximumAvoidGoals)

    /// The library times until which each goal of ``avoidGoals`` is avoided (`avoidgoaltimes`).
    var avoidGoalTimes = [Float](repeating: 0, count: BotGoalSystem.maximumAvoidGoals)
}

/// An item of the level: one the map places, a bot roam point, or an item a player dropped (`levelitem_t`).
public struct LevelItem: Sendable, Equatable {
    /// The item's goal number: its place among the map's items from 1, or the map's item count plus its entity
    /// for a dropped item (`number`).
    public var number: Int32 = 0

    /// The index of the item's description in the item configuration (`iteminfo`).
    public var itemInfo: Int32 = 0

    /// Which game types and players the item is kept from, and whether it is a roam point (`flags`).
    public var flags = LevelItemFlags()

    /// A roam point's weight, from its `weight` key (`weight`).
    public var weight: Float = 0

    /// Where the item is (`origin`).
    public var origin = Vector3.zero

    /// The area a bot goes to for the item, 0 when no bot can reach it (`goalareanum`).
    public var goalArea: Int32 = 0

    /// Where in ``goalArea`` the bot goes (`goalorigin`).
    public var goalOrigin = Vector3.zero

    /// The game entity the item is linked to, 0 for none yet (`entitynum`).
    public var entity: Int32 = 0

    /// The library time a dropped item disappears, 0 for an item of the map (`timeout`).
    public var timeout: Float = 0
}

/// The flags of a level item (`IFL_*`).
public struct LevelItemFlags: OptionSet, Sendable, Hashable {
    /// The bits as id stores them.
    public let rawValue: Int32

    /// Creates a set from id's bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// Not in free-for-all or tournament games, from the entity's `notfree` key (`IFL_NOTFREE`).
    public static let notFreeForAll = LevelItemFlags(rawValue: 1)

    /// Not in team games, from `notteam` (`IFL_NOTTEAM`).
    public static let notTeam = LevelItemFlags(rawValue: 2)

    /// Not in single player, from `notsingle` (`IFL_NOTSINGLE`).
    public static let notSinglePlayer = LevelItemFlags(rawValue: 4)

    /// Never a bot's goal, from `notbot` (`IFL_NOTBOT`).
    public static let notBot = LevelItemFlags(rawValue: 8)

    /// An `item_botroam` point (`IFL_ROAM`).
    public static let roam = LevelItemFlags(rawValue: 16)
}

/// A named place of the map, from a `target_location` entity (`maplocation_t`).
public struct MapLocation: Sendable, Equatable {
    /// Where it is (`origin`).
    public var origin = Vector3.zero

    /// The area it is in, 0 for none (`areanum`).
    public var area: Int32 = 0

    /// Its name, the entity's `message` (`name`).
    public var name = ""
}

/// A place bots camp at, from an `info_camp` entity (`campspot_t`).
public struct CampSpot: Sendable, Equatable {
    /// Where it is (`origin`).
    public var origin = Vector3.zero

    /// The area it is in (`areanum`).
    public var area: Int32 = 0

    /// Its name, the entity's `message` (`name`).
    public var name = ""

    /// The entity's `range` (`range`).
    public var range: Float = 0

    /// The entity's `weight` (`weight`).
    public var weight: Float = 0

    /// The entity's `wait` (`wait`).
    public var wait: Float = 0

    /// The entity's `random` (`random`).
    public var random: Float = 0
}
