// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmnet.c (`BotGetLongTermGoal`: the `PATROL_BACK` steps of `LTG_PATROL`)

extension NativeGame {
    /// Returns the patrol point a bot goes to after touching one, and its patrol flags (the `PATROL_BACK` steps of
    /// `LTG_PATROL`).
    ///
    /// A bot walks the list one way; at its end it turns round, and when there is nowhere to turn to it has no
    /// point left.
    ///
    /// ```swift
    /// NativeGame.patrolStep(from: 2, count: 3, flags: [])  // (1, [.back])
    /// ```
    ///
    /// - Parameters:
    ///   - current: The index of the point touched.
    ///   - count: The number of patrol points.
    ///   - flags: The bot's patrol flags.
    /// - Returns: The next point's index (`nil` for none) and the flags, with ``PatrolFlags/back`` set while the bot
    ///   walks back.
    static func patrolStep(from current: Int, count: Int, flags: PatrolFlags) -> (point: Int?, flags: PatrolFlags) {
        let previous = current > 0 ? current - 1 : nil
        let next = current + 1 < count ? current + 1 : nil
        var flags = flags
        if flags.contains(.back) {
            if let previous { return (previous, flags) }
            flags.remove(.back)
            return (next, flags)
        }
        if let next { return (next, flags) }
        flags.insert(.back)
        return (previous, flags)
    }
}
