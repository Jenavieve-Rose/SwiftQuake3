// SPDX-License-Identifier: GPL-2.0-or-later

/// A system call that the game module makes of the server (`gameImport_t`, `g_public.h`).
///
/// The raw value is the call's number. These are the calls below 100. From 100 on come the calls that every module
/// has (`SharedSystemCall`), and from 200 on those of the bot library, which arrives in Phase 14. ``GameBridge``
/// asks `SharedSystemCall` first, then this type, and switches over it with no default, so a call that is added
/// here must be handled there.
///
/// ```swift
/// guard let call = GameImport(rawValue: number) else { throw .unknownSystemCall(number) }
/// ```
enum GameImport: Int32, CaseIterable, Sendable {
    /// Prints text on the console: the text.
    case print = 0

    /// Stops the game with a message: the message.
    case error = 1

    /// Gives the engine's clock in milliseconds.
    case milliseconds = 2

    /// Creates a variable and fills the module's copy: the copy, the name, the default value and the flags.
    case registerVariable = 3

    /// Refreshes the module's copy of a variable when the variable changed: the copy.
    case updateVariable = 4

    /// Sets a variable: the name and the value.
    case setVariable = 5

    /// Gives a variable's value as an integer: the name.
    case variableInteger = 6

    /// Copies a variable's value into a buffer: the name, the buffer and its size.
    case variableText = 7

    /// Gives the number of words of the command being run.
    case argumentCount = 8

    /// Copies a word of the command being run: its number, the buffer and its size.
    case argument = 9

    /// Opens a file: the path, where its handle goes and the mode. Gives the file's length.
    case openFile = 10

    /// Reads from a file: the buffer, the count and the handle.
    case readFile = 11

    /// Writes to a file: the bytes, the count and the handle.
    case writeFile = 12

    /// Closes a file: the handle.
    case closeFile = 13

    /// Adds text to the command buffer: when it runs and the text.
    case consoleCommand = 14

    /// Tells the server where the entities and players are: the entities, their count and size, the players and
    /// their size.
    case locateGameData = 15

    /// Drops a client: its number and the reason.
    case dropClient = 16

    /// Sends a reliable command to one client, or to all of them for −1: the number and the text.
    case serverCommand = 17

    /// Sets a configstring: its number and the text.
    case setConfigurationString = 18

    /// Copies a configstring: its number, the buffer and its size.
    case configurationString = 19

    /// Copies a client's user information: its number, the buffer and its size.
    case userInfo = 20

    /// Replaces a client's user information: its number and the text.
    case setUserInfo = 21

    /// Copies the text of the server's public variables: the buffer and its size.
    case serverInfo = 22

    /// Gives an entity the shape of a part of the map, and links it: the entity and the part's name.
    case setMapModel = 23

    /// Traces a box through the world and the entities: the result, the start, the box, the end, the entity to
    /// pass over and what stops it.
    case trace = 24

    /// Gives what is at a point: the point and the entity to pass over.
    case pointContents = 25

    /// Gives whether one point can see the other through the map's visibility and areas: both points.
    case isInPotentiallyVisibleSet = 26

    /// Gives whether one point can see the other through the map's visibility alone: both points.
    case isInPotentiallyVisibleSetIgnoringPortals = 27

    /// Opens or closes the portal an entity is in: the entity and whether it opens.
    case adjustAreaPortal = 28

    /// Gives whether two areas are connected: both areas.
    case areasConnected = 29

    /// Puts an entity in the world: the entity.
    case linkEntity = 30

    /// Takes an entity out of the world: the entity.
    case unlinkEntity = 31

    /// Lists the entities in a box: the box's corners, the list and its size. Gives the count.
    case entitiesInBox = 32

    /// Gives whether a box touches an entity: the box's corners and the entity.
    case entityContact = 33

    /// Gives a free client slot for a bot, or −1.
    case allocateBotClient = 34

    /// Frees a bot's client slot: its number.
    case freeBotClient = 35

    /// Copies a client's last command: its number and where the command goes.
    case userCommand = 36

    /// Copies the next word of the map's entity text: the buffer and its size. Gives whether there was one.
    case entityToken = 37

    /// Lists files: the folder, the extension, the buffer and its size. Gives the count.
    case listFiles = 38

    /// Makes a polygon for the bot library's debugging view: its colour, its corner count and the corners.
    case createDebugPolygon = 39

    /// Removes a polygon of the debugging view: its number.
    case deleteDebugPolygon = 40

    /// Writes the local date and time: where they go. Gives the seconds since 1970.
    case realTime = 41

    /// Rounds a vector to whole numbers: the vector.
    case snapVector = 42

    /// Traces a capsule through the world and the entities, with the arguments of ``trace``.
    case traceCapsule = 43

    /// Gives whether a capsule touches an entity, with the arguments of ``entityContact``.
    case entityContactCapsule = 44

    /// Moves in a file: the handle, the offset and where it is counted from.
    case seekFile = 45

    /// The first number of the bot library's calls, which come in Phase 14 (`BOTLIB_SETUP`).
    static let firstBotLibraryCall: Int32 = 200

    /// The bot library's call that asks whether a map for bots is loaded (`BOTLIB_AAS_INITIALIZED`).
    ///
    /// The game asks it as a player joins, even with bots off. Until Phase 14 the answer is no, which id's library
    /// gives too while `bot_enable` is 0.
    static let isNavigationLoadedCall: Int32 = 304
}

/// A call that the server makes of the game module (`gameExport_t`, `g_public.h`).
///
/// ```swift
/// try machine.call(GameExport.runFrame.rawValue, arguments: [time])
/// ```
enum GameExport: Int32, Sendable {
    /// Starts the game: the level's time, a random seed and whether it is a restart.
    case initialise = 0

    /// Ends the game: whether it will restart.
    case shutdown = 1

    /// Asks the game to let a client in: its number, whether it is new and whether it is a bot. Gives the address of
    /// a reason to refuse, or 0.
    case clientConnect = 2

    /// Puts a client in the world: its number.
    case clientBegin = 3

    /// Tells the game a client's user information changed: its number.
    case clientUserInfoChanged = 4

    /// Tells the game a client left: its number.
    case clientDisconnect = 5

    /// Runs a command a client sent, whose words the game reads with ``GameImport/argument``: its number.
    case clientCommand = 6

    /// Moves a client by its last command: its number.
    case clientThink = 7

    /// Runs a frame of the game: the level's time.
    case runFrame = 8

    /// Offers the game a console command it may claim. Gives whether it did.
    case consoleCommand = 9

    /// Runs the bots' thinking (`BOTAI_START_FRAME`): the time.
    case botStartFrame = 10
}
