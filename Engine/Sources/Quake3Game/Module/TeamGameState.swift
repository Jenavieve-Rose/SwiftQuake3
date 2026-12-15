// SPDX-License-Identifier: GPL-2.0-or-later

/// Where each flag of a capture-the-flag game is, and when it was last taken and captured (`teamgame_t`,
/// `g_team.c`).
///
/// ``NativeGame/initialiseTeamGame()`` clears it when a team game starts, and the flag rules keep it as players
/// take, drop, return and capture flags. ``redStatus`` and ``blueStatus`` are sent to every client in the
/// `CS_FLAGSTATUS` configuration string whenever one changes.
///
/// ```swift
/// game.teamGame.redStatus = FlagStatus.taken.rawValue
/// ```
struct TeamGameState: Sendable {
    /// The level time of the last capture, in milliseconds (`last_flag_capture`).
    var lastFlagCapture: Float = 0

    /// The team whose flag was last captured on, by `team_t` number (`last_capture_team`).
    var lastCaptureTeam: Int32 = 0

    /// Where the red flag is, a ``FlagStatus`` raw value, or -1 before the first update (`redStatus`).
    var redStatus: Int32 = 0

    /// Where the blue flag is, a ``FlagStatus`` raw value, or -1 before the first update (`blueStatus`).
    var blueStatus: Int32 = 0

    /// Where the neutral flag of *Team Arena*'s one-flag game is, a ``FlagStatus`` raw value (`flagStatus`).
    var neutralStatus: Int32 = 0

    /// The level time the red team last took the blue flag, in milliseconds (`redTakenTime`), which the
    /// take sound waits 10 seconds after.
    var redTakenTime: Int32 = 0

    /// The level time the blue team last took the red flag, in milliseconds (`blueTakenTime`).
    var blueTakenTime: Int32 = 0
}

/// Where a flag is (`flagStatus_t`, `g_team.h`).
///
/// The capture-the-flag game sends each flag's status as a digit: 0 at its base, 1 taken, 2 dropped. The
/// two middle cases belong to *Team Arena*'s one-flag game.
enum FlagStatus: Int32, Sendable {
    /// At its base (`FLAG_ATBASE`).
    case atBase = 0

    /// Carried by a player (`FLAG_TAKEN`).
    case taken = 1

    /// The neutral flag, carried by a red player (`FLAG_TAKEN_RED`).
    case takenByRed = 2

    /// The neutral flag, carried by a blue player (`FLAG_TAKEN_BLUE`).
    case takenByBlue = 3

    /// Lying where its carrier died (`FLAG_DROPPED`).
    case dropped = 4
}
