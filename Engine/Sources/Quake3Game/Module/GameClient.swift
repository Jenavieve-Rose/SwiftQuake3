// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
public import Quake3Networking

/// One client slot of the native game module (`gclient_t`, `g_local.h`).
///
/// ``NativeGame`` keeps 64; entity *n* below 64 has client *n* while the level allows that many. ``playerState``
/// is what the server reads and sends; ``persistent`` lasts until the next level or team change, ``session`` across
/// levels (through the `session` variables), and the rest is cleared at each respawn.
///
/// ```swift
/// var client = GameClient()
/// client.persistent.connection = .connecting
/// ```
public struct GameClient: Sendable {
    /// The state the server sends to the client (`ps`).
    public var playerState = PlayerState()

    /// What stays across respawns (`pers`).
    public var persistent = ClientPersistent()

    /// What stays across levels (`sess`).
    public var session = ClientSession()

    /// A Boolean value that indicates whether the player wants to leave the intermission (`readyToExit`).
    public var isReadyToExit = false

    /// A Boolean value that indicates whether the player passes through walls (`noclip`).
    public var isNoClipping = false

    /// The level time of the player's last command (`lastCmdTime`).
    public var lastCommandTime: Int32 = 0

    /// The buttons held in the last command (`buttons`).
    public var buttons: Int32 = 0

    /// The buttons held in the command before (`oldbuttons`).
    public var oldButtons: Int32 = 0

    /// The buttons pressed since the game last looked (`latched_buttons`).
    public var latchedButtons: Int32 = 0

    /// Where the player was before this frame's move (`oldOrigin`).
    public var oldOrigin = Vector3()

    /// The damage armour took this frame (`damage_armor`).
    public var damageArmour: Int32 = 0

    /// The damage health took this frame (`damage_blood`).
    public var damageBlood: Int32 = 0

    /// The push this frame's damage gave (`damage_knockback`).
    public var damageKnockback: Int32 = 0

    /// Where this frame's damage came from (`damage_from`).
    public var damageFrom = Vector3()

    /// A Boolean value that indicates whether this frame's damage came from the world, not a place (`damage_fromWorld`).
    public var isDamageFromWorld = false

    /// How many railgun hits in a row, for the "impressive" award (`accurateCount`).
    public var accurateCount: Int32 = 0

    /// How many shots the player fired (`accuracy_shots`).
    public var accuracyShots: Int32 = 0

    /// How many of them hit (`accuracy_hits`).
    public var accuracyHits: Int32 = 0

    /// The client this player last killed (`lastkilled_client`).
    public var lastKilledClient: Int32 = 0

    /// The client that last hurt this player (`lasthurt_client`).
    public var lastHurtClient: Int32 = 0

    /// How that client hurt this player, `MOD_*` (`lasthurt_mod`).
    public var lastHurtMethod: Int32 = 0

    /// The level time after which a dead player can respawn (`respawnTime`).
    public var respawnTime: Int32 = 0

    /// The level time after which an idle player is kicked (`inactivityTime`).
    public var inactivityTime: Int32 = 0

    /// A Boolean value that indicates whether the player was warned of the kick (`inactivityWarning`).
    public var isInactivityWarned = false

    /// The level time at which award icons are cleared (`rewardTime`).
    public var rewardTime: Int32 = 0

    /// The level time at which a player under water starts to drown (`airOutTime`).
    public var airOutTime: Int32 = 0

    /// The level time of the player's last kill, for the "excellent" award (`lastKillTime`).
    public var lastKillTime: Int32 = 0

    /// A Boolean value that indicates whether the grappling hook's fire button is held (`fireHeld`).
    public var isFireHeld = false

    /// The player's grappling hook while it is out (`hook`).
    public var hook: Int?

    /// The level time at which the player last changed teams (`switchTeamTime`).
    public var switchTeamTime: Int32 = 0

    /// The milliseconds since the last once-a-second rule ran, such as health counting down (`timeResidual`).
    public var timeResidual: Int32 = 0

    /// Creates a client slot as id's `memset` leaves it.
    public init() {}
}

/// Whether a client slot holds a player (`clientConnected_t`, `g_local.h`).
///
/// ``ClientPersistent/connection`` holds one.
///
/// ```swift
/// if client.persistent.connection == .connected { ranks.append(number) }
/// ```
public enum ClientConnection: Int32, Sendable {
    /// No one (`CON_DISCONNECTED`).
    case disconnected = 0

    /// A player loading the level (`CON_CONNECTING`).
    case connecting = 1

    /// A player in the game (`CON_CONNECTED`).
    case connected = 2
}

/// How a spectator watches (`spectatorState_t`, `g_local.h`).
///
/// ``ClientSession/spectatorState`` holds one.
///
/// ```swift
/// client.session.spectatorState = .free
/// ```
public enum SpectatorState: Int32, Sendable {
    /// Not a spectator (`SPECTATOR_NOT`).
    case none = 0

    /// Flying around (`SPECTATOR_FREE`).
    case free = 1

    /// Following a player (`SPECTATOR_FOLLOW`).
    case following = 2

    /// Looking at the scores (`SPECTATOR_SCOREBOARD`).
    case scoreboard = 3
}

/// What a client keeps across levels (`clientSession_t`, `g_local.h`).
///
/// The game writes it to the variable `session` followed by the client's number when it shuts down, and reads it
/// back when the client reconnects (`g_session.c`).
///
/// ```swift
/// client.session.team = .spectator
/// ```
public struct ClientSession: Sendable {
    /// The player's team, as a `team_t` number (`sessionTeam`).
    public var team: Int32 = 0

    /// The level time at which the player started to spectate, for who plays next (`spectatorTime`).
    public var spectatorTime: Int32 = 0

    /// How the player watches, as a `spectatorState_t` number (`spectatorState`).
    public var spectatorState: Int32 = 0

    /// The client the player follows; −1 and −2 follow the first and second players (`spectatorClient`).
    public var spectatorClient: Int32 = 0

    /// Tournament wins (`wins`).
    public var wins: Int32 = 0

    /// Tournament losses (`losses`).
    public var losses: Int32 = 0

    /// A Boolean value that indicates whether the player leads their team, as 0 or 1 (`teamLeader`).
    public var teamLeader: Int32 = 0

    /// Creates a session as id's `memset` leaves it.
    public init() {}
}

/// What a client keeps across respawns but not across levels or team changes (`clientPersistant_t`, `g_local.h`).
///
/// ```swift
/// client.persistent.netName = "Sarge"
/// ```
public struct ClientPersistent: Sendable {
    /// Whether the slot holds a player (`connected`).
    public var connection = ClientConnection.disconnected

    /// The player's last command, kept for its angles (`cmd`).
    public var command = UserCommand()

    /// A Boolean value that indicates whether the player is on this machine (`localClient`).
    public var isLocal = false

    /// A Boolean value that indicates whether the player has spawned at the map's initial spawn point once
    /// already (`initialSpawn`).
    public var isInitialSpawn = false

    /// A Boolean value that indicates whether the client predicts item pickups (`predictItemPickup`).
    public var predictsItemPickup = false

    /// A Boolean value that indicates whether the client moves in fixed steps (`pmoveFixed`).
    public var isMoveFixed = false

    /// The player's name, at most 35 bytes (`netname`).
    public var netName = ""

    /// The player's most health, lowered by a handicap (`maxHealth`).
    public var maximumHealth: Int32 = 0

    /// The level time at which the player entered the game (`enterTime`).
    public var enterTime: Int32 = 0

    /// How many votes the player has called (`voteCount`).
    public var voteCount: Int32 = 0

    /// How many team votes the player has called (`teamVoteCount`).
    public var teamVoteCount: Int32 = 0

    /// A Boolean value that indicates whether the client wants team overlay updates (`teamInfo`).
    public var wantsTeamInformation = false

    /// Where the player is in a team game, and what it has done for its team (`teamState`).
    public var teamState = PlayerTeamState()

    /// Creates the persistent part as id's `memset` leaves it.
    public init() {}
}
