// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Networking

/// The `game` module ported to Swift: the server-side rules of Quake III Arena 1.32b (`code/game`).
///
/// The server makes one for each level, and again for each `map_restart`, as id's engine reloads the bytecode; so
/// what id keeps in globals and statics is stored here and starts afresh with it. It reaches the engine only through
/// ``services`` (id's `trap_*` calls), and the engine reaches it only through ``GameModule``, and its entities and
/// players through ``GameState`` (design doc D-5). The retail bytecode is the oracle: given the same calls, this
/// module makes the same calls back and leaves the same state.
///
/// Where id does arithmetic in `float`, so does this, with the bytecode's rules (``GameMath``); its C library
/// (`bg_lib.c`) is ``GameRandom``, ``QVMLibrary`` and ``QVMFormat``.
///
/// ```swift
/// var game = NativeGame(services: bridge)
/// try game.initialise(levelTime: 0, randomSeed: seed, isRestart: false)
/// try game.runFrame(levelTime: 100)
/// ```
public struct NativeGame: ~Copyable {
    /// The engine's side of the calls (`trap_*`, `g_syscalls.c`).
    let services: any GameServices

    /// Every entity, the first 64 for clients (`g_entities`).
    var entities = [GameEntity](repeating: GameEntity(), count: EntityState.maximumCount)

    /// Every client slot (`g_clients`).
    var clients = [GameClient](repeating: GameClient(), count: Self.clientLimit)

    /// The level (`level`).
    var level = GameLevel()

    /// The module's copies of the console variables, by ``GameSetting`` (`vmCvar_t` globals).
    var settings = [GameVariable](repeating: GameVariable(handle: 0), count: GameSetting.allCases.count)

    /// The change count of each row of ``GameVariableRow/table`` when the module last looked
    /// (`cvarTable_t.modificationCount`).
    var seenModificationCounts = [Int32](repeating: 0, count: GameVariableRow.table.count)

    /// The bytecode's random numbers (`rand`, `bg_lib.c`).
    var random = GameRandom(seed: 0)

    /// How many bytes of the module's 256 KB pool are allocated (`allocPoint`, `g_mem.c`).
    var allocatedBytes = 0

    /// The shaders the level has replaced (`remappedShaders`, `g_utils.c`).
    var shaderRemaps: [ShaderRemap] = []

    /// The change count of `g_password` that `CheckCvars` last saw (its static `lastMod`).
    var lastPasswordModificationCount: Int32 = -1

    /// The banned addresses (`ipFilters`, `g_svcmds.c`).
    var ipFilters: [IPFilter] = []

    /// Which items of the item list the level uses (`itemRegistered`, `g_items.c`).
    var registeredItems = [Bool](repeating: false, count: GameItem.all.count)

    /// Which of the three death animations the next player to die without being gibbed plays, from 0 to 2.
    ///
    /// It is `player_die`'s static `i` (`g_combat.c`), so it cycles through all players.
    var deathAnimation = 0

    /// Where the flags are in a capture-the-flag game (`teamgame`, `g_team.c`).
    var teamGame = TeamGameState()

    /// The models of the first three players standing on the single-player podium, first to third (`podium1`
    /// to `podium3`, `g_arenas.c`).
    var podiumPlayers: [Int?] = [nil, nil, nil]

    /// The bot AI's bots, clock, variables and lists, which id keeps in the globals of `ai_*.c` and `g_bot.c`.
    var bots = BotAIState()

    /// How many client slots there can be (`MAX_CLIENTS`).
    static let clientLimit = 64

    /// The number of the world entity (`ENTITYNUM_WORLD`).
    static let worldEntity = EntityState.maximumCount - 2

    /// The number that means no entity (`ENTITYNUM_NONE`).
    static let noEntity = EntityState.maximumCount - 1

    /// The size of the module's memory pool in bytes (`POOLSIZE`, `g_mem.c`).
    static let poolSize = 256 * 1024

    /// Creates a module that hasn't started; the server calls ``initialise(levelTime:randomSeed:isRestart:)`` next.
    ///
    /// - Parameter services: The engine's side of the calls.
    public init(services: any GameServices) {
        self.services = services
    }

    /// Makes the module anew, as id's engine reloads the bytecode for a `map_restart` (`VM_Restart`).
    public mutating func restart() {
        self = NativeGame(services: services)
    }

    /// Returns the module's copy of a console variable.
    ///
    /// - Parameter setting: The variable.
    /// - Returns: The copy as the module last brought it up to date.
    public func variable(_ setting: GameSetting) -> GameVariable { settings[setting.rawValue] }

    /// Prints text on the server's console (`G_Printf`).
    ///
    /// - Parameters:
    ///   - format: The text, with `vsprintf`'s specifiers.
    ///   - arguments: The values for the specifiers.
    func print(_ format: String, _ arguments: QVMArgument...) {
        services.print(QVMFormat.format(format, arguments: arguments))
    }
}

/// A shader the level shows in place of another (`shaderRemap_t`, `g_utils.c`).
///
/// ```swift
/// game.shaderRemaps.append(ShaderRemap(old: "textures/a", new: "textures/b", timeOffset: 0))
/// ```
struct ShaderRemap: Sendable {
    /// The shader replaced (`oldShader`).
    var old: String

    /// The shader shown in its place (`newShader`).
    var new: String

    /// The level time, in seconds, the new shader's animation starts at (`timeOffset`).
    var timeOffset: Float
}
