// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// What the native `cgame` module knows of the level it shows: the game state, the server's rules, the media
/// and the players (`cgs_t`, `cg_local.h`).
///
/// ``NativeClientGame`` starts a new one at `CG_Init`, fills it from the game state and its configuration
/// strings, and changes it when a `cs` server command changes a string. It lasts until the module unloads.
///
/// ```swift
/// if level.gameType >= GameType.team.rawValue { drawTeamOverlay() }
/// ```
struct ClientGameLevel: Sendable {
    /// The game state's configuration strings, as the module last read them (`gameState`).
    var configurationStrings = [String](repeating: "", count: 1024)

    /// The window's size in pixels (`vidWidth` and `vidHeight` of `glconfig`).
    var screenSize = ScreenSize(width: 0, height: 0)

    /// The factor from the 640 × 480 layout to the window's width (`screenXScale`).
    var screenXScale: Float = 0

    /// The factor from the 640 × 480 layout to the window's height (`screenYScale`).
    var screenYScale: Float = 0

    /// The offset of the layout from the window's left, in pixels; always 0 in baseq3 (`screenXBias`).
    var screenXBias: Float = 0

    /// The number of the last server command the module has run (`serverCommandSequence`).
    var serverCommandSequence: Int32 = 0

    /// The number of the last snapshot the module has asked for (`processedSnapshotNum`).
    var processedSnapshotNumber: Int32 = 0

    /// Whether the server runs on this machine, from `sv_running` (`localServer`).
    var isLocalServer = false

    /// The game type, as a `gametype_t` number (`gametype`).
    var gameType: Int32 = 0

    /// The server's `dmflags` (`dmflags`).
    var deathmatchFlags: Int32 = 0

    /// The server's `teamflags` (`teamflags`).
    var teamFlags: Int32 = 0

    /// The score that ends the level, or 0 (`fraglimit`).
    var fragLimit: Int32 = 0

    /// The captures that end the level, or 0 (`capturelimit`).
    var captureLimit: Int32 = 0

    /// The minutes after which the level ends, or 0 (`timelimit`).
    var timeLimit: Int32 = 0

    /// The number of client slots on the server (`maxclients`).
    var maximumClients: Int32 = 0

    /// The map's path, such as `maps/q3dm17.bsp` (`mapname`).
    var mapName = ""

    /// The red team's name (`redTeam`).
    var redTeam = ""

    /// The blue team's name (`blueTeam`).
    var blueTeam = ""

    /// The level time when the vote was called, or 0 for none (`voteTime`).
    var voteTime: Int32 = 0

    /// The votes for (`voteYes`).
    var voteYes: Int32 = 0

    /// The votes against (`voteNo`).
    var voteNo: Int32 = 0

    /// Whether the vote changed since it was last drawn, which beeps (`voteModified`).
    var isVoteModified = false

    /// What the vote is about (`voteString`).
    var voteText = ""

    /// For the red team and the blue team, the level time when its vote was called, or 0 (`teamVoteTime`).
    var teamVoteTimes: [Int32] = [0, 0]

    /// For each team, its votes for (`teamVoteYes`).
    var teamVoteYes: [Int32] = [0, 0]

    /// For each team, its votes against (`teamVoteNo`).
    var teamVoteNo: [Int32] = [0, 0]

    /// For each team, whether its vote changed since it was last drawn (`teamVoteModified`).
    var isTeamVoteModified = [false, false]

    /// For each team, what its vote is about (`teamVoteString`).
    var teamVoteTexts = ["", ""]

    /// The server time when the level started (`levelStartTime`).
    var levelStartTime: Int32 = 0

    /// The first place's score, or the red team's (`scores1`).
    var firstScore: Int32 = 0

    /// The second place's score, or the blue team's (`scores2`).
    var secondScore: Int32 = 0

    /// The red flag's status in capture the flag: 0 at base, 1 taken, 2 dropped, or -1 (`redflag`).
    var redFlag: Int32 = 0

    /// The blue flag's status, as for ``redFlag`` (`blueflag`).
    var blueFlag: Int32 = 0

    /// The one flag's status in *Team Arena*'s one-flag game, or -1 (`flagStatus`).
    var flagStatus: Int32 = 0

    /// The handles of the models the server named, by their configuration string's number (`gameModels`).
    var gameModels = [Int32](repeating: 0, count: 256)

    /// The handles of the sounds the server named, by their configuration string's number (`gameSounds`).
    var gameSounds = [Int32](repeating: 0, count: 256)

    /// The number of the map's models, the world included (`numInlineModels`).
    var inlineModelCount: Int32 = 0

    /// The render handles of the map's models, by number; 0 is unused (`inlineDrawModel`).
    var inlineDrawModels = [Int32](repeating: 0, count: 256)

    /// The centres of the map's models' bounds, where their sounds play (`inlineModelMidpoints`).
    var inlineModelMidpoints = [Vector3](repeating: Vector3(), count: 256)

    /// What the module knows of each client slot (`clientinfo`).
    var clients = [ClientInformation](repeating: ClientInformation(), count: 64)

    /// The team chat's lines, in a ring of ``teamChatLineCount`` (`teamChatMsgs`).
    var teamChatLines = [String](repeating: "", count: teamChatLineCount)

    /// The level time each team chat line arrived (`teamChatMsgTimes`).
    var teamChatTimes = [Int32](repeating: 0, count: teamChatLineCount)

    /// The number of team chat lines added so far; the next goes at this modulo the height (`teamChatPos`).
    var teamChatPosition: Int32 = 0

    /// The number of the oldest team chat line still drawn (`teamLastChatPos`).
    var teamLastChatPosition: Int32 = 0

    /// The handles of the module's own media (`media`).
    var media = ClientGameMedia()

    /// The most team chat lines kept (`TEAMCHAT_HEIGHT`).
    static let teamChatLineCount = 8

    /// The characters in a team chat line before it wraps (`TEAMCHAT_WIDTH`).
    static let teamChatWidth = 80
}
