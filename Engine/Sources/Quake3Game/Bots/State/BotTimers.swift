// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.h (the `*_time` and `*_range` fields of `bot_state_t` outside team play)

/// The times at which a bot does or stops doing things, and two ranges (`bot_state_t`, `ai_main.h`).
///
/// ``BotState/timers`` holds them. Each time is in seconds of ``BotAIState/floatTime``, the library's clock; the
/// AI sets one to a time ahead and checks whether ``BotAIState/floatTime`` has passed it. A reset bot has them all
/// at 0, so each has already passed.
///
/// ```swift
/// bots.states[client].timers.longTermGoal = bots.floatTime + 60
/// if bots.states[client].timers.check < bots.floatTime { try lookForNearbyItems(client) }
/// ```
struct BotTimers: Sendable, Equatable {
    /// The time the long-term goal ends (`ltg_time`).
    var longTermGoal: Float = 0

    /// The time the nearby goal ends (`nbg_time`).
    var nearbyGoal: Float = 0

    /// The time the bot respawns (`respawn_time`).
    var respawn: Float = 0

    /// The time the bot started a chat while dead (`respawnchat_time`).
    var respawnChat: Float = 0

    /// The time the bot stops chasing its enemy (`chase_time`).
    var chase: Float = 0

    /// The time the enemy was last visible (`enemyvisible_time`).
    var enemyVisible: Float = 0

    /// The time to look for nearby items again (`check_time`).
    var check: Float = 0

    /// The time the bot stops standing still (`stand_time`).
    var stand: Float = 0

    /// The time the bot last chose a chat (`lastchat_time`).
    var lastChat: Float = 0

    /// The time to think about the kamikaze again, in Team Arena (`kamikaze_time`).
    var kamikaze: Float = 0

    /// The time to think about the invulnerability again, in Team Arena (`invulnerability_time`).
    var invulnerability: Float = 0

    /// The time to look for an enemy while standing (`standfindenemy_time`).
    var standFindEnemy: Float = 0

    /// The time the bot strafes in one direction until (`attackstrafe_time`).
    var attackStrafe: Float = 0

    /// The time the bot stops crouching in a fight (`attackcrouch_time`).
    var attackCrouch: Float = 0

    /// The time the bot chases during an attack until (`attackchase_time`).
    var attackChase: Float = 0

    /// The time the bot jumped in a fight (`attackjump_time`).
    var attackJump: Float = 0

    /// The time before the bot reacts to an enemy it saw (`enemysight_time`).
    var enemySight: Float = 0

    /// The time the enemy died (`enemydeath_time`).
    var enemyDeath: Float = 0

    /// The time the enemy's origin and velocity were stored (`enemyposition_time`).
    var enemyPosition: Float = 0

    /// The time the bot may be away from the area it defends until (`defendaway_time`).
    var defendAway: Float = 0

    /// The longest travel time, in hundredths of a second, the bot goes from the area it defends
    /// (`defendaway_range`).
    var defendAwayRange: Float = 0

    /// The time the bot may be away from rushing to its base until (`rushbaseaway_time`).
    var rushBaseAway: Float = 0

    /// The time the bot may be away from attacking the enemy's base until (`attackaway_time`).
    var attackAway: Float = 0

    /// The time the bot may be away from harvesting until, in Team Arena (`harvestaway_time`).
    var harvestAway: Float = 0

    /// The time the bot roams in capture the flag until (`ctfroam_time`).
    var ctfRoam: Float = 0

    /// The time the bot killed its enemy (`killedenemy_time`).
    var killedEnemy: Float = 0

    /// The time the bot arrived at the team mate it goes with (`arrive_time`).
    var arrive: Float = 0

    /// The time the bot last had air (`lastair_time`).
    var lastAir: Float = 0

    /// The time the bot last teleported (`teleport_time`).
    var teleport: Float = 0

    /// The time the bot last camped (`camp_time`).
    var camp: Float = 0

    /// How far the bot strays from its camp spot (`camp_range`).
    var campRange: Float = 0

    /// The time the bot started to change weapons (`weaponchange_time`).
    var weaponChange: Float = 0

    /// The time the bot waits to fire until (`firethrottlewait_time`).
    var fireThrottleWait: Float = 0

    /// The time the bot fires until (`firethrottleshoot_time`).
    var fireThrottleShoot: Float = 0

    /// The time the bot was last not blocked (`notblocked_time`).
    var notBlocked: Float = 0

    /// The time an avoid spot blocked the bot (`blockedbyavoidspot_time`).
    var blockedByAvoidSpot: Float = 0

    /// The time the bot last predicted obstacles (`predictobstacles_time`).
    var predictObstacles: Float = 0
}
