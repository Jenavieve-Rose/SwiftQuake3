// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_interface.c, botlib/be_interface.h

public import Quake3FileSystem
public import Quake3Foundation

/// The bot library: area awareness, elementary actions and the AI the game's bots call (`botlib_export_t`,
/// `be_interface.c`).
///
/// id's library was a set of globals behind a table of functions. Here it is one value with no global state (audit
/// A14.1), which the server owns and the game module reaches through its bot-library calls, 200 and up, or through
/// its services when it runs natively (design decision D-5). Each part is a stored property here with its calls in
/// an extension of its own: the library's variables, the elementary actions (``actions``), and, as later chunks
/// bring them, the area awareness system (14.2–14.5) and the AI states (14.7). A call of a part that isn't ported
/// yet throws `EngineError.drop` naming the chunk that brings it.
///
/// The game sets the library's variables, then sets it up (``setUp(world:)``), loads a map's areas
/// (``loadMap(_:world:)``) and starts each frame (``startFrame(time:world:)``). Every call that reaches the world
/// takes it as a ``BotLibraryImport`` for that call alone.
///
/// ```swift
/// var library = BotLibrary(files: files)
/// library.setVariable("maxclients", to: "64")
/// let status = try library.setUp(world: world)
/// ```
public struct BotLibrary: Sendable {
    /// The game's files, which the library reads its map areas and its configuration from.
    public let files: GameFileSystem

    /// The library's own variables (`libvar_t`, `l_libvar.c`), which the game sets before setup and shutting
    /// down throws away.
    public internal(set) var variables = LibraryVariables()

    /// A Boolean value that indicates whether the library has been set up and not shut down since
    /// (`botlibglobals.botlibsetup`).
    public internal(set) var isSetUp = false

    /// The number of clients the library keeps state for, from its `maxclients` variable at setup
    /// (`botlibglobals.maxclients`).
    public internal(set) var maximumClients: Int32 = 0

    /// The number of entities the library keeps state for, from its `maxentities` variable at setup
    /// (`botlibglobals.maxentities`).
    public internal(set) var maximumEntities: Int32 = 0

    /// The library's `bot_developer` variable when it was set up, which makes it print more (`bot_developer`).
    public internal(set) var developer: Int32 = 0

    /// The bots' inputs, which the game's elementary actions fill and read back (`be_ea.c`).
    public var actions = ElementaryActions()

    /// The area awareness system: the map's areas, routes and entities (`aasworld`, `be_aas_main.c`).
    public var navigation = AASWorld()

    /// The goal AI: the item configuration, the level's items, map locations and camp spots, and the bots' goal
    /// states (`be_ai_goal.c`).
    public var goals = BotGoalSystem()

    /// The movement AI: the bots' move states and the types of the map's brush models (`be_ai_move.c`).
    public var movement = BotMovementSystem()

    /// The weapon AI: the weapon configuration and the bots' weapon states (`be_ai_weap.c`).
    public var weapons = BotWeaponSystem()

    /// The library's random numbers: the C library's `rand` of id's Windows build, which `random()` and `crandom()`
    /// read in every `be_ai_*.c` file (`q_shared.h`).
    ///
    /// One generator for the whole library, as id's one C library had, so the draws come in id's order.
    public var random = WindowsRandom()

    /// The precompiler the AI reads its configuration through: characters, weights, chats and the rest, below the
    /// `botfiles` folder (`BOTFILESBASEFOLDER`, `PC_SetBaseFolder`).
    public var precompiler: Precompiler

    /// The bots' characters, by handle (`botcharacters`, `be_ai_char.c`).
    public var characters = BotCharacters()

    /// The weight configurations read so far, and the cache of them by file (`weightFileList`, `be_ai_weight.c`).
    public var weights = WeightConfigurations()

    /// The chat code's files, chat states and loaded chats (`be_ai_chat.c`).
    public internal(set) var chat = BotChatSystem()

    /// The time of the library's frame in seconds, which the chat code stamps and compares lines with
    /// (`AAS_Time`).
    ///
    /// id reads the area awareness world's time, set by each `BotLibStartFrame`. Until the library holds that
    /// world, the host sets it here.
    public var areaTime: Float = 0

    /// Creates a library that isn't set up (`GetBotLibAPI`).
    ///
    /// - Parameter files: The game's files.
    public init(files: GameFileSystem) {
        self.files = files
        precompiler = Precompiler(environment: ScriptEnvironment(files: files))
    }

    /// Returns `true` if the library is set up; otherwise prints that a call came too early and returns `false`
    /// (`BotLibSetup`, `be_interface.c`).
    ///
    /// - Parameters:
    ///   - name: The call's name, which the error names.
    ///   - world: Where the error is printed.
    /// - Returns: Whether the library is set up.
    func checkSetUp(_ name: String, world: some BotLibraryImport) -> Bool {
        guard isSetUp else {
            world.print(.error, "\(name): bot library used before being setup\n")
            return false
        }
        return true
    }

    /// Returns `true` if a client number is in range; otherwise prints why not and returns `false`
    /// (`ValidClientNumber`, `be_interface.c`).
    ///
    /// The range is from 0 to ``maximumClients`` inclusive, one past the last client, as id's check is.
    ///
    /// - Parameters:
    ///   - number: The client's number.
    ///   - name: The call's name, which the error names.
    ///   - world: Where the error is printed.
    /// - Returns: Whether the number is in range.
    func isValidClient(_ number: Int32, _ name: String, world: some BotLibraryImport) -> Bool {
        guard number < 0 || number > maximumClients else { return true }
        world.print(.error, "\(name): invalid client number \(number), [0, \(maximumClients)]\n")
        return false
    }

    /// Returns `true` if an entity number is in range; otherwise prints why not and returns `false`
    /// (`ValidEntityNumber`, `be_interface.c`).
    ///
    /// The range is from 0 to ``maximumEntities`` inclusive, one past the last entity, as id's check is.
    ///
    /// - Parameters:
    ///   - number: The entity's number.
    ///   - name: The call's name, which the error names.
    ///   - world: Where the error is printed.
    /// - Returns: Whether the number is in range.
    func isValidEntity(_ number: Int32, _ name: String, world: some BotLibraryImport) -> Bool {
        guard number < 0 || number > maximumEntities else { return true }
        world.print(.error, "\(name): invalid entity number \(number), [0, \(maximumEntities)]\n")
        return false
    }

    /// Returns the error a call of a part that isn't ported yet throws.
    ///
    /// - Parameters:
    ///   - part: What the call needs, as in "the bot library's area awareness".
    ///   - chunk: The design-doc chunk that brings it.
    /// - Returns: The error, `EngineError.drop`.
    static func notYetPorted(_ part: String, comesWith chunk: String) -> EngineError {
        .drop("The bot library's \(part) comes with \(chunk)")
    }
}
