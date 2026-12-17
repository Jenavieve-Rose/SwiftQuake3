// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.h (`bot_state_t`, `MAX_ITEMS`, `MAX_PROXMINES`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

/// Everything the game's bot AI knows about one bot (`bot_state_t`, `ai_main.h`).
///
/// ``BotAIState/states`` holds one for each client slot. `BotAISetupClient` fills a slot when a bot joins and
/// `BotAIShutdownClient` clears it; `BotResetState` clears all but the bot's identity and library states when the
/// level changes or the bot enters the intermission. Each AI frame copies the bot's player state into
/// ``currentPlayerState``, and the deathmatch AI reads and writes the rest.
///
/// id's fields are kept with their types made Swift's: the library's states are typed handles, the AI node an
/// enum, flags option sets, and entity and client numbers `Int`s with id's values (-1 for none where id uses it,
/// and 0 after a reset, as id's `memset` leaves them). The many times are in ``timers`` and the team play in
/// ``team``, so that each part is a type of its own.
///
/// Later chunks' code reaches a bot as `bots.states[client]`, a stored property of the game, so that a method of
/// ``NativeGame`` can change it and still call the engine with `&self`:
///
/// ```swift
/// bots.states[client].thinkTime = thinkTime
/// bots.states[client].origin = bots.states[client].currentPlayerState.origin
/// ```
struct BotState: Sendable {
    /// The bytes id's state takes in the module's 256 KB pool, which `G_Alloc` counts (`sizeof(bot_state_t)`).
    static let memorySize = 9088

    /// The number of item counts in ``inventory`` (`MAX_ITEMS`).
    static let inventoryCount = 256

    /// The number of entity event times in ``entityEventTimes`` (`entityeventTime[1024]`).
    static let entityEventCount = 1024

    /// The most proximity mines a bot keeps track of (`MAX_PROXMINES`).
    static let proximityMineCapacity = 64

    /// The longest team leader's name id keeps, with the terminating zero (`teamleader[32]`).
    static let nameCapacity = 32

    /// A Boolean value that indicates whether id has allocated this slot's state from the pool (`botstates[i]`
    /// not `NULL`); a slot keeps its allocation after its bot leaves.
    var isAllocated = false

    /// A Boolean value that indicates whether a bot uses the state (`inuse`).
    var isInUse = false

    /// The milliseconds of think time the bot has saved up (`botthink_residual`).
    var thinkResidual: Int32 = 0

    /// The bot's client number (`client`).
    var client = 0

    /// The bot's entity number (`entitynum`).
    var entity = 0

    /// The bot's player state, copied at the start of each AI frame (`cur_ps`).
    var currentPlayerState = PlayerState()

    /// The player state's entity flags in the last frame (`last_eFlags`).
    var lastEntityFlags: Int32 = 0

    /// The command the bot sent last, sent again each server frame (`lastucmd`).
    var lastUserCommand = UserCommand()

    /// The time of each entity's last event the bot reacted to (`entityeventTime`).
    var entityEventTimes = [Int32](repeating: 0, count: Self.entityEventCount)

    /// What the bot was added with (`settings`).
    var settings = BotSettings()

    /// The node of the AI's state machine the bot is in, or `nil` before the first (`ainode`).
    var node: BotNode?

    /// The time the bot thinks this frame, in seconds (`thinktime`).
    var thinkTime: Float = 0

    /// The bot's origin (`origin`).
    var origin = Vector3.zero

    /// The bot's velocity (`velocity`).
    var velocity = Vector3.zero

    /// How the bot stands, as `PRESENCE_*` bits (`presencetype`).
    var presence: Int32 = 0

    /// The bot's eyes (`eye`).
    var eye = Vector3.zero

    /// The reachability area the bot is in (`areanum`).
    var area: Int32 = 0

    /// How much of each item the bot has, by `INVENTORY_*` index (`inventory`).
    var inventory = [Int32](repeating: 0, count: Self.inventoryCount)

    /// The ways the bot may travel, as `TFL_*` bits (`tfl`).
    var travelFlags: Int32 = 0

    /// What the bot did this frame (`flags`).
    var flags = BotFlags()

    /// A Boolean value that indicates whether the bot waits to respawn (`respawn_wait`).
    var isWaitingToRespawn = false

    /// The bot's health in the last frame the AI saw it hurt (`lasthealth`).
    var lastHealth: Int32 = 0

    /// The player the bot killed last (`lastkilledplayer`).
    var lastKilledPlayer = 0

    /// The player that killed the bot last (`lastkilledby`).
    var lastKilledBy = 0

    /// How the bot died, a `MOD_*` number (`botdeathtype`).
    var deathType: Int32 = 0

    /// How the bot's enemy died (`enemydeathtype`).
    var enemyDeathType: Int32 = 0

    /// A Boolean value that indicates whether the bot killed itself (`botsuicide`).
    var isSuicide = false

    /// A Boolean value that indicates whether the bot's enemy killed itself (`enemysuicide`).
    var isEnemySuicide = false

    /// The AI frames left before the bot's setup is done, 4 after a setup (`setupcount`).
    var setupCount: Int32 = 0

    /// A Boolean value that indicates whether the map restarts (`map_restart`).
    var isMapRestarting = false

    /// A Boolean value that indicates whether the bot chatted when it entered the game (`entergamechat`).
    var hasEnterGameChat = false

    /// How often the bot died, for interbreeding (`num_deaths`).
    var deaths: Int32 = 0

    /// How often the bot killed, for interbreeding (`num_kills`).
    var kills: Int32 = 0

    /// The player the bot takes revenge on (`revenge_enemy`).
    var revengeEnemy = 0

    /// How often that player killed the bot (`revenge_kills`).
    var revengeKills: Int32 = 0

    /// The bot's health in the last frame (`lastframe_health`).
    var lastFrameHealth: Int32 = 0

    /// The bot's hit count in the last frame (`lasthitcount`).
    var lastHitCount: Int32 = 0

    /// Whom the bot chats to, a `CHAT_*` number (`chatto`).
    var chatTo: Int32 = 0

    /// The character's walker characteristic, from 0 to 1 (`walker`).
    var walker: Float = 0

    /// The bot's own clock, the think times summed, in seconds (`ltime`).
    var localTime: Float = 0

    /// The time the bot entered the game, in seconds of ``BotAIState/floatTime`` (`entergame_time`).
    var enterGameTime: Float = 0

    /// The goal area the bot last predicted obstacles for (`predictobstacles_goalareanum`).
    var predictObstaclesGoalArea: Int32 = 0

    /// The point the bot aims at (`aimtarget`).
    var aimTarget = Vector3.zero

    /// The enemy's velocity half a second ago, in a fight (`enemyvelocity`).
    var enemyVelocity = Vector3.zero

    /// The enemy's origin half a second ago, in a fight (`enemyorigin`).
    var enemyOrigin = Vector3.zero

    /// The kamikaze body the bot runs from, in Team Arena (`kamikazebody`).
    var kamikazeBody = 0

    /// The proximity mines the bot knows of, at most ``proximityMineCapacity`` (`proxmines`, `numproxmines`).
    var proximityMines: [Int] = []

    /// The bot's character (`character`).
    var character: BotCharacterHandle?

    /// The bot's move state (`ms`).
    var moveState: BotMoveStateHandle?

    /// The bot's goal state (`gs`).
    var goalState: BotGoalStateHandle?

    /// The bot's chat state (`cs`).
    var chatState: BotChatStateHandle?

    /// The bot's weapon state (`ws`).
    var weaponState: BotWeaponStateHandle?

    /// The bot's enemy's entity, or -1 for none (`enemy`).
    var enemy = 0

    /// The last reachability area the enemy was in (`lastenemyareanum`).
    var lastEnemyArea: Int32 = 0

    /// The enemy's last origin in a reachability area (`lastenemyorigin`).
    var lastEnemyOrigin = Vector3.zero

    /// The weapon the bot holds (`weaponnum`).
    var weapon: Int32 = 0

    /// The bot's view angles, without the player state's delta angles between frames (`viewangles`).
    var viewAngles = Vector3.zero

    /// The view angles the bot turns towards (`ideal_viewangles`).
    var idealViewAngles = Vector3.zero

    /// How fast the view turns, in degrees a frame, for pitch, yaw and roll (`viewanglespeed`).
    var viewAngleSpeed = Vector3.zero

    /// The bot's times and ranges (the `*_time` fields).
    var timers = BotTimers()

    /// The bot's team play (the team goal, leader and formation fields).
    var team = BotTeamState()

    /// The slots for the things the bot must activate, ``BotActivateGoal/stackCapacity`` of them
    /// (`activategoalheap`).
    ///
    /// The slots stay in place: a goal pushed takes the free slot used longest ago, and its
    /// ``BotActivateGoal/next`` names the slot below it; ``activateStack`` names the top.
    var activateGoalSlots = [BotActivateGoal](repeating: BotActivateGoal(), count: BotActivateGoal.stackCapacity)

    /// The slot in ``activateGoalSlots`` of the goal on top of the stack, or `nil` for an empty stack
    /// (`activatestack`).
    var activateStack: Int?
}
