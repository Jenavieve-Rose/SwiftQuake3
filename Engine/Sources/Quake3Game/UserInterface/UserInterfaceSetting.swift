public import Quake3Commands
// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A console variable the native `q3_ui` module keeps a copy of (the `vmCvar_t` globals of `ui_main.c`).
///
/// ``NativeUserInterface`` registers them at `UI_Init` in the order of `cvarTable`, which is the order of the
/// cases, and brings them up to date at each refresh while it catches keys (`UI_UpdateCvars`). Each case's comment
/// ends with the variable's name; ``row`` gives its name, default value and flags.
///
/// ```swift
/// let limit = ui.variable(.ffaFragLimit).integer
/// ```
public enum UserInterfaceSetting: Int, CaseIterable, Sendable {
    /// The frag limit the start-server menu offers for free for all (`ui_ffa_fraglimit`).
    case ffaFragLimit

    /// The time limit, in minutes, the start-server menu offers for free for all (`ui_ffa_timelimit`).
    case ffaTimeLimit

    /// The frag limit offered for tournaments (`ui_tourney_fraglimit`).
    case tournamentFragLimit

    /// The time limit offered for tournaments (`ui_tourney_timelimit`).
    case tournamentTimeLimit

    /// The frag limit offered for team deathmatch (`ui_team_fraglimit`).
    case teamFragLimit

    /// The time limit offered for team deathmatch (`ui_team_timelimit`).
    case teamTimeLimit

    /// Whether team deathmatch is offered with friendly fire (`ui_team_friendly`).
    case teamFriendlyFire

    /// The capture limit offered for capture the flag (`ui_ctf_capturelimit`).
    case captureLimit

    /// The time limit offered for capture the flag (`ui_ctf_timelimit`).
    case captureTimeLimit

    /// Whether capture the flag is offered with friendly fire (`ui_ctf_friendly`).
    case captureFriendlyFire

    /// A file of arenas read in place of `scripts/arenas.txt` (`g_arenasFile`).
    case arenasFile

    /// A file of bots read in place of `scripts/bots.txt` (`g_botsFile`).
    case botsFile

    /// The best finish on each single-player level at skill 1 (`g_spScores1`).
    case singlePlayerScores1

    /// The best finish on each single-player level at skill 2 (`g_spScores2`).
    case singlePlayerScores2

    /// The best finish on each single-player level at skill 3 (`g_spScores3`).
    case singlePlayerScores3

    /// The best finish on each single-player level at skill 4 (`g_spScores4`).
    case singlePlayerScores4

    /// The best finish on each single-player level at skill 5 (`g_spScores5`).
    case singlePlayerScores5

    /// The medals won in single player, by award (`g_spAwards`).
    case singlePlayerAwards

    /// The tier films already shown (`g_spVideos`).
    case singlePlayerVideos

    /// The skill of single player's bots, from 1 to 5 (`g_spSkill`).
    case singlePlayerSkill

    /// The single-player level last chosen (`ui_spSelection`).
    case singlePlayerSelection

    /// The master server the server browser asks (`ui_browserMaster`).
    case browserMaster

    /// The game type the server browser shows (`ui_browserGameType`).
    case browserGameType

    /// What the server browser sorts by (`ui_browserSortKey`).
    case browserSortKey

    /// Whether the server browser shows full servers (`ui_browserShowFull`).
    case browserShowsFull

    /// Whether the server browser shows empty servers (`ui_browserShowEmpty`).
    case browserShowsEmpty

    /// How long ejected brass stays, in milliseconds (`cg_brassTime`).
    case brassTime

    /// The crosshair drawn, 0 for none (`cg_drawCrosshair`).
    case drawCrosshair

    /// Whether the name of the player under the crosshair is drawn (`cg_drawCrosshairNames`).
    case drawCrosshairNames

    /// Whether shots leave marks on walls (`cg_marks`).
    case marks

    /// Favourite server 1's address (`server1`).
    case server1

    /// Favourite server 2's address (`server2`).
    case server2

    /// Favourite server 3's address (`server3`).
    case server3

    /// Favourite server 4's address (`server4`).
    case server4

    /// Favourite server 5's address (`server5`).
    case server5

    /// Favourite server 6's address (`server6`).
    case server6

    /// Favourite server 7's address (`server7`).
    case server7

    /// Favourite server 8's address (`server8`).
    case server8

    /// Favourite server 9's address (`server9`).
    case server9

    /// Favourite server 10's address (`server10`).
    case server10

    /// Favourite server 11's address (`server11`).
    case server11

    /// Favourite server 12's address (`server12`).
    case server12

    /// Favourite server 13's address (`server13`).
    case server13

    /// Favourite server 14's address (`server14`).
    case server14

    /// Favourite server 15's address (`server15`).
    case server15

    /// Favourite server 16's address (`server16`).
    case server16

    /// Whether the CD key was checked this session (`ui_cdkeychecked`).
    case cdKeyChecked

    /// The variable's name, default value and flags, from `cvarTable` in `ui_main.c`.
    public var row: (name: String, defaultValue: String, flags: ConsoleVariableFlags) { Self.rows[rawValue] }

    /// Every variable's name, default value and flags, in the order of the cases.
    private static let rows: [(name: String, defaultValue: String, flags: ConsoleVariableFlags)] = [
        ("ui_ffa_fraglimit", "20", .archive),
        ("ui_ffa_timelimit", "0", .archive),
        ("ui_tourney_fraglimit", "0", .archive),
        ("ui_tourney_timelimit", "15", .archive),
        ("ui_team_fraglimit", "0", .archive),
        ("ui_team_timelimit", "20", .archive),
        ("ui_team_friendly", "1", .archive),
        ("ui_ctf_capturelimit", "8", .archive),
        ("ui_ctf_timelimit", "30", .archive),
        ("ui_ctf_friendly", "0", .archive),
        ("g_arenasFile", "", [.initialisation, .readOnly]),
        ("g_botsFile", "", [.initialisation, .readOnly]),
        ("g_spScores1", "", [.archive, .readOnly]),
        ("g_spScores2", "", [.archive, .readOnly]),
        ("g_spScores3", "", [.archive, .readOnly]),
        ("g_spScores4", "", [.archive, .readOnly]),
        ("g_spScores5", "", [.archive, .readOnly]),
        ("g_spAwards", "", [.archive, .readOnly]),
        ("g_spVideos", "", [.archive, .readOnly]),
        ("g_spSkill", "2", [.archive, .latched]),
        ("ui_spSelection", "", .readOnly),
        ("ui_browserMaster", "0", .archive),
        ("ui_browserGameType", "0", .archive),
        ("ui_browserSortKey", "4", .archive),
        ("ui_browserShowFull", "1", .archive),
        ("ui_browserShowEmpty", "1", .archive),
        ("cg_brassTime", "2500", .archive),
        ("cg_drawCrosshair", "4", .archive),
        ("cg_drawCrosshairNames", "1", .archive),
        ("cg_marks", "1", .archive),
        ("server1", "", .archive),
        ("server2", "", .archive),
        ("server3", "", .archive),
        ("server4", "", .archive),
        ("server5", "", .archive),
        ("server6", "", .archive),
        ("server7", "", .archive),
        ("server8", "", .archive),
        ("server9", "", .archive),
        ("server10", "", .archive),
        ("server11", "", .archive),
        ("server12", "", .archive),
        ("server13", "", .archive),
        ("server14", "", .archive),
        ("server15", "", .archive),
        ("server16", "", .archive),
        ("ui_cdkeychecked", "0", .readOnly),
    ]
}
