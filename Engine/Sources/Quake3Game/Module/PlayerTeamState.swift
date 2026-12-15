// SPDX-License-Identifier: GPL-2.0-or-later

/// What a player has done for its team this level, and whether it has started playing (`playerTeamState_t`,
/// `g_local.h`).
///
/// `ClientBegin` sets ``phase`` to ``Phase/beginning`` and `ClientSpawn` to ``Phase/active``; the team rules
/// (`g_team.c`) count the rest for the scoreboard's awards.
///
/// ```swift
/// client.persistent.teamState.phase = .active
/// ```
public struct PlayerTeamState: Sendable {
    /// Whether a player has spawned in a team game yet (`playerTeamStateState_t`).
    public enum Phase: Int32, Sendable {
        /// Starting a team game, so the player spawns at its base (`TEAM_BEGIN`).
        case beginning = 0

        /// Playing (`TEAM_ACTIVE`).
        case active = 1
    }

    /// Whether the player has spawned yet (`state`).
    public var phase = Phase.beginning

    /// The index of the location the team overlay shows the player at (`location`).
    public var location: Int32 = 0

    /// How many flags the player has captured (`captures`).
    public var captures: Int32 = 0

    /// How many times the player has defended the base (`basedefense`).
    public var baseDefences: Int32 = 0

    /// How many times the player has defended its flag carrier (`carrierdefense`).
    public var carrierDefences: Int32 = 0

    /// How many flags the player has returned (`flagrecovery`).
    public var flagRecoveries: Int32 = 0

    /// How many enemy flag carriers the player has fragged (`fragcarrier`).
    public var carrierFrags: Int32 = 0

    /// How many captures the player has assisted (`assists`).
    public var assists: Int32 = 0

    /// The level time the player last hurt an enemy flag carrier, in milliseconds (`lasthurtcarrier`).
    public var lastCarrierHurtTime: Float = 0

    /// The level time the player last returned a flag, in milliseconds (`lastreturnedflag`).
    public var lastFlagReturnTime: Float = 0

    /// The level time the player took the flag it carries, in milliseconds (`flagsince`).
    public var flagTakenTime: Float = 0

    /// The level time the player last fragged an enemy flag carrier, in milliseconds (`lastfraggedcarrier`).
    public var lastCarrierFragTime: Float = 0

    /// Creates the state as id's `memset` leaves it.
    public init() {}
}
