// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/be_ai_goal.h (`bot_goal_t`, `GFL_*`), game/ai_dmnet.c (`GFL_AIR`)

public import Quake3Foundation

/// A place a bot can go to: an item, a spot to camp or roam to, a team mate, a flag (`bot_goal_t`, `be_ai_goal.h`).
///
/// The goal AI hands goals out (the top of a bot's goal stack, a level item, a camp spot), and the game's AI makes
/// its own for team mates, flags and waypoints. ``area`` is the reachability area the bot routes to; ``mins`` and
/// ``maxs`` are the box, around ``origin``, that the bot touches to reach it; ``number`` names the level item or
/// map location when there is one, and ``itemInfo`` the item's configuration.
///
/// ```swift
/// var goal = BotGoal()
/// goal.origin = teammateOrigin
/// goal.area = area
/// goal.entity = teammate
/// goal.mins = Vector3(-8, -8, -8)
/// goal.maxs = Vector3(8, 8, 8)
/// ```
public struct BotGoal: Sendable, Equatable {
    /// The goal's position in the world (`origin`).
    public var origin = Vector3.zero

    /// The reachability area the goal is in, or 0 for none (`areanum`).
    public var area: Int32 = 0

    /// The lowest corner of the goal's box, from ``origin`` (`mins`).
    public var mins = Vector3.zero

    /// The highest corner of the goal's box, from ``origin`` (`maxs`).
    public var maxs = Vector3.zero

    /// The entity the goal is, such as an item or a player, or 0 for none (`entitynum`).
    public var entity: Int32 = 0

    /// The level item's or map location's number in the goal AI's lists (`number`).
    public var number: Int32 = 0

    /// What kind of goal it is (`flags`).
    public var flags = BotGoalFlags()

    /// The item's configuration in the goal AI's item list (`iteminfo`).
    public var itemInfo: Int32 = 0

    /// Creates a goal at the world's origin with no area, entity or item.
    public init() {}
}

/// What kind of goal a ``BotGoal`` is (`GFL_*`, `be_ai_goal.h` and `ai_dmnet.c`).
///
/// The goal AI sets the first three on the goals it hands out; the game's AI adds ``air`` for the goal of
/// coming up for air.
///
/// ```swift
/// if goal.flags.contains(.dropped) { avoidTime = 0 }
/// ```
public struct BotGoalFlags: OptionSet, Sendable, Hashable {
    /// The bits as the goal stores them.
    public let rawValue: Int32

    /// Creates flags from their bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// The goal is an item (`GFL_ITEM`).
    public static let item = BotGoalFlags(rawValue: 1)

    /// The goal is a place to roam to (`GFL_ROAM`).
    public static let roam = BotGoalFlags(rawValue: 2)

    /// The goal is an item a player dropped (`GFL_DROPPED`).
    public static let dropped = BotGoalFlags(rawValue: 4)

    /// The goal is a place with air, for a bot under water (`GFL_AIR`, `ai_dmnet.c`).
    public static let air = BotGoalFlags(rawValue: 128)
}
