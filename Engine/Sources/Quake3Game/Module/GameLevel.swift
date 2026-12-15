// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3FileSystem
public import Quake3Foundation

/// What the native game module knows about the level it runs (`level_locals_t`, `g_local.h`).
///
/// ``NativeGame`` makes a new one at each `G_InitGame`, which is what id's `memset` of `level` does. Where id
/// keeps a pointer into its entities or clients, this keeps a number.
///
/// ```swift
/// var level = GameLevel()
/// level.time = levelTime
/// level.startTime = levelTime
/// ```
public struct GameLevel: Sendable {
    /// How many entities are in use, from entity 0; never fewer than 64 once the game starts (`num_entities`).
    public var entityCount = 0

    /// The level time at which warm-up ends: 0 for none, −1 while waiting for players (`warmupTime`).
    public var warmUpTime: Int32 = 0

    /// The log file `g_log` names, while it is open (`logFile`).
    public var logFile: GameFileHandle?

    /// How many client slots the level has, `sv_maxclients` when it started (`maxclients`).
    public var maximumClients = 0

    /// How many frames have run (`framenum`).
    public var frameNumber: Int32 = 0

    /// The level time in milliseconds (`time`).
    public var time: Int32 = 0

    /// The level time of the frame before, so that movers can back up (`previousTime`).
    public var previousTime: Int32 = 0

    /// The level time at which the level started (`startTime`).
    public var startTime: Int32 = 0

    /// Each team's score, by `team_t` number (`teamScores`).
    public var teamScores: [Int32] = [0, 0, 0, 0]

    /// The level time of the last team location update (`lastTeamLocationTime`).
    public var lastTeamLocationTime: Int32 = 0

    /// A Boolean value that indicates whether the clients' saved sessions are ignored, because the game type
    /// changed (`newSession`).
    public var isNewSession = false

    /// A Boolean value that indicates whether the level waits for a `map_restart` (`restarted`).
    public var isRestarted = false

    /// How many slots hold a player (`numConnectedClients`).
    public var connectedClientCount = 0

    /// How many of them aren't spectators, those still connecting included (`numNonSpectatorClients`).
    public var nonSpectatorClientCount = 0

    /// How many are connected and not spectators (`numPlayingClients`).
    public var playingClientCount = 0

    /// The connected clients, best score first (`sortedClients`).
    public var sortedClients = [Int32](repeating: 0, count: 64)

    /// The first player that automatic spectators follow, or −1 (`follow1`).
    public var firstFollowed: Int32 = 0

    /// The second, or −1 (`follow2`).
    public var secondFollowed: Int32 = 0

    /// The sound of standing in lava or slime (`snd_fry`).
    public var frySound: Int32 = 0

    /// The change count of `g_warmup` the warm-up last saw (`warmupModificationCount`).
    public var warmUpModificationCount: Int32 = 0

    /// The command the current vote runs if it passes (`voteString`).
    public var voteText = ""

    /// What the current vote shows (`voteDisplayString`).
    public var voteDisplayText = ""

    /// The level time at which the current vote was called, or 0 (`voteTime`).
    public var voteTime: Int32 = 0

    /// The level time at which a passed vote's command runs, or 0 (`voteExecuteTime`).
    public var voteExecuteTime: Int32 = 0

    /// How many voted yes (`voteYes`).
    public var voteYes: Int32 = 0

    /// How many voted no (`voteNo`).
    public var voteNo: Int32 = 0

    /// How many players can vote, bots left out (`numVotingClients`).
    public var votingClientCount: Int32 = 0

    /// The command of each team's vote, red then blue (`teamVoteString`).
    public var teamVoteText = ["", ""]

    /// The level time each team's vote was called (`teamVoteTime`).
    public var teamVoteTime: [Int32] = [0, 0]

    /// How many of each team voted yes (`teamVoteYes`).
    public var teamVoteYes: [Int32] = [0, 0]

    /// How many of each team voted no (`teamVoteNo`).
    public var teamVoteNo: [Int32] = [0, 0]

    /// How many of each team can vote (`numteamVotingClients`).
    public var teamVotingClientCount: [Int32] = [0, 0]

    /// A Boolean value that indicates whether the map's entities are being spawned (`spawning`).
    public var isSpawning = false

    /// The keys and values of the entity being spawned (`spawnVars`).
    public var spawnVariables: [(key: String, value: String)] = []

    /// How many bytes the keys and values take, each with its terminating zero (`numSpawnVarChars`).
    public var spawnVariableByteCount = 0

    /// The level time at which a limit was hit, or 0; the intermission starts a second later
    /// (`intermissionQueued`).
    public var intermissionQueued: Int32 = 0

    /// The level time at which the intermission started, or 0 (`intermissiontime`).
    public var intermissionTime: Int32 = 0

    /// The map to change to (`changemap`).
    public var changeMap: String?

    /// A Boolean value that indicates whether a player wants to leave the intermission (`readyToExit`).
    public var isReadyToExit = false

    /// The level time at which the first player wanted to leave (`exitTime`).
    public var exitTime: Int32 = 0

    /// Where the intermission is seen from, also where spectators start (`intermission_origin`).
    public var intermissionOrigin = Vector3()

    /// Which way the intermission looks (`intermission_angle`).
    public var intermissionAngles = Vector3()

    /// A Boolean value that indicates whether the target locations are linked (`locationLinked`).
    public var isLocationLinked = false

    /// The first target location (`locationHead`).
    public var locationHead: Int?

    /// The next of the bodies to use (`bodyQueIndex`).
    public var bodyQueueIndex = 0

    /// The entities that hold dead players' bodies (`bodyQue`).
    public var bodyQueue: [Int] = []

    /// Creates a level as id's `memset` leaves it.
    public init() {}
}
