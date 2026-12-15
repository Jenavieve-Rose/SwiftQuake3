// SPDX-License-Identifier: GPL-2.0-or-later

/// The indices of the configuration strings the game modules use, beyond the engine's own (`CS_*`, `bg_public.h`).
///
/// The server keeps 1,024 configuration strings and sends each change to every client. The engine uses the first
/// two (server and system information); the game module sets the rest, and the client game reads them. Ranges
/// such as ``models`` start at the index of entry 0, which is never used: model 1 is at `models + 1`.
///
/// ```swift
/// try services.setConfigurationString("baseq3-1", at: GameConfigurationStrings.gameVersion, in: &game)
/// ```
public enum GameConfigurationStrings {
    /// The music the level plays, from the map's `music` key (`CS_MUSIC`).
    public static let music = 2

    /// The map's message, shown while players connect (`CS_MESSAGE`).
    public static let message = 3

    /// The server's message of the day, `g_motd` (`CS_MOTD`).
    public static let messageOfTheDay = 4

    /// The level time at which warm-up ends, −1 while waiting for players, or empty (`CS_WARMUP`).
    public static let warmUp = 5

    /// The best score, or the red team's (`CS_SCORES1`).
    public static let firstScore = 6

    /// The second-best score, or the blue team's (`CS_SCORES2`).
    public static let secondScore = 7

    /// The level time at which the current vote was called, or empty (`CS_VOTE_TIME`).
    public static let voteTime = 8

    /// What the current vote is about (`CS_VOTE_STRING`).
    public static let voteText = 9

    /// How many voted yes (`CS_VOTE_YES`).
    public static let voteYes = 10

    /// How many voted no (`CS_VOTE_NO`).
    public static let voteNo = 11

    /// The time of each team's vote, red then blue (`CS_TEAMVOTE_TIME`).
    public static let teamVoteTime = 12

    /// What each team's vote is about (`CS_TEAMVOTE_STRING`).
    public static let teamVoteText = 14

    /// How many of each team voted yes (`CS_TEAMVOTE_YES`).
    public static let teamVoteYes = 16

    /// How many of each team voted no (`CS_TEAMVOTE_NO`).
    public static let teamVoteNo = 18

    /// The game's version, ``gameVersionText`` (`CS_GAME_VERSION`).
    public static let gameVersion = 20

    /// The level time at which the level started, so that the clock shows the current level (`CS_LEVEL_START_TIME`).
    public static let levelStartTime = 21

    /// `1` once a limit is hit and the intermission is about to start (`CS_INTERMISSION`).
    public static let intermission = 22

    /// Where the flags are, in capture the flag (`CS_FLAGSTATUS`).
    public static let flagStatus = 23

    /// The shaders the level has replaced, as `old=new:time@` entries (`CS_SHADERSTATE`).
    public static let shaderState = 24

    /// What the bots are thinking, for debugging (`CS_BOTINFO`).
    public static let botInformation = 25

    /// A `0` or `1` for each item in the item list, telling clients which to load (`CS_ITEMS`).
    public static let items = 27

    /// The models, one name each, from index 1 (`CS_MODELS`).
    public static let models = 32

    /// How many models there can be, entry 0 included (`MAX_MODELS`).
    public static let modelCount = 256

    /// The sounds, one name each, from index 1 (`CS_SOUNDS`).
    public static let sounds = models + modelCount

    /// How many sounds there can be, entry 0 included (`MAX_SOUNDS`).
    public static let soundCount = 256

    /// Each client's information, by client number (`CS_PLAYERS`).
    public static let players = sounds + soundCount

    /// The names of the map's places, for team overlays (`CS_LOCATIONS`).
    public static let locations = players + 64

    /// The game's version as it is sent to clients (`GAME_VERSION`).
    public static let gameVersionText = "baseq3-1"
}
