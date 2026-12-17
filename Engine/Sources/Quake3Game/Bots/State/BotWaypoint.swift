// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.h (`bot_waypoint_t`, `bot_activategoal_t`, `MAX_ACTIVATESTACK`, `MAX_ACTIVATEAREAS`),
// game/ai_dmq3.c (`MAX_WAYPOINTS`, `botai_waypoints`, `botai_freewaypoints`)

import Quake3BotLibrary
import Quake3Foundation

/// A named place a bot was told to check or patrol (`bot_waypoint_t`, `ai_main.h`).
///
/// Team orders make them (14.9f) and the waypoint code keeps them (14.9b); a bot holds its lists in
/// ``BotTeamState/checkpoints`` and ``BotTeamState/patrolPoints``, in id's linked order. Every waypoint of every
/// bot comes from one pool of ``BotWaypointPool/capacity``.
///
/// ```swift
/// let point = BotWaypoint(name: "red base", goal: goal)
/// bots.states[client].team.patrolPoints.append(point)
/// ```
struct BotWaypoint: Sendable, Equatable {
    /// The longest name id keeps, with the terminating zero (`name[32]`).
    static let nameCapacity = 32

    /// The waypoint's name (`name`).
    var name = ""

    /// Where it is (`goal`).
    var goal = BotGoal()
}

/// How many waypoints the bots hold between them, out of id's fixed pool (`botai_waypoints`, `ai_dmq3.c`).
///
/// id keeps 128 waypoints and a free list; a waypoint is taken when a bot is given a check or patrol point and
/// given back when the bot drops its list. Only how many are taken changes what the game does, so that is what
/// the pool keeps. ``BotAIState/waypoints`` holds the one pool.
///
/// ```swift
/// guard bots.waypoints.take() else { return nil }
/// ```
struct BotWaypointPool: Sendable, Equatable {
    /// The number of waypoints in id's pool (`MAX_WAYPOINTS`).
    static let capacity = 128

    /// The number taken.
    private(set) var inUse = 0

    /// Takes a waypoint from the pool, and returns `true` if there was one; otherwise, `false` (the free list
    /// `botai_freewaypoints` in `BotCreateWayPoint`).
    ///
    /// - Returns: `true` if a waypoint was free; otherwise, `false`.
    mutating func take() -> Bool {
        guard inUse < Self.capacity else { return false }
        inUse += 1
        return true
    }

    /// Gives waypoints back to the pool (`BotFreeWaypoints`).
    ///
    /// - Parameter count: How many.
    mutating func giveBack(_ count: Int) { inUse = max(0, inUse - count) }

    /// Empties the pool (`BotInitWaypoints`).
    mutating func reset() { inUse = 0 }
}

/// Something a bot must shoot or press to open its way, such as a button for a door (`bot_activategoal_t`,
/// `ai_main.h`).
///
/// The activation code (14.9c) pushes one on the bot's stack (``BotState/activateStack``, kept in the slots of
/// ``BotState/activateGoalSlots``) when a blocked route needs it, and pops it when the way is open; up to
/// ``stackCapacity`` wait at once. While one waits, the routing areas the blocking
/// entity sits in can be switched off, so that the bot looks for another way.
///
/// ```swift
/// var activate = BotActivateGoal()
/// activate.goal = buttonGoal
/// activate.shoot = true
/// ```
struct BotActivateGoal: Sendable, Equatable {
    /// The most activate goals a bot keeps at once (`MAX_ACTIVATESTACK`).
    static let stackCapacity = 8

    /// The most routing areas one goal switches off (`MAX_ACTIVATEAREAS`).
    static let areaCapacity = 32

    /// The button or trigger to activate (`goal`).
    var goal = BotGoal()

    /// The time by which the bot must have activated it, in seconds of ``BotAIState/floatTime`` (`time`).
    var time: Float = 0

    /// The time the bot started to activate it (`start_time`).
    var startTime: Float = 0

    /// The time the bot used it (`justused_time`).
    var justUsedTime: Float = 0

    /// A Boolean value that indicates whether the bot must shoot it (`shoot`).
    var shoot = false

    /// The weapon to shoot it with (`weapon`).
    var weapon: Int32 = 0

    /// The point to shoot at (`target`).
    var target = Vector3.zero

    /// The origin of the entity that blocks the way (`origin`).
    var origin = Vector3.zero

    /// The routing areas the blocking entity switched off, at most ``areaCapacity`` (`areas`, `numareas`).
    var areas: [Int32] = []

    /// A Boolean value that indicates whether ``areas`` are switched off for routing (`areasdisabled`).
    var areasDisabled = false

    /// A Boolean value that indicates whether the goal is on the bot's stack (`inuse`).
    var isInUse = false

    /// The slot in ``BotState/activateGoalSlots`` of the goal below this one on the stack, or `nil` at the bottom
    /// (`next`).
    var next: Int?
}
