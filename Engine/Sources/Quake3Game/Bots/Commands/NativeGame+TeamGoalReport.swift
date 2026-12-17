// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_cmd.c (`BotPrintTeamGoal`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Prints a bot's team goal and how long it keeps it, for developers (`BotPrintTeamGoal`, `ai_cmd.c`).
    ///
    /// id compiles it only with `DEBUG`, which the retail game was built without, so 1.32b never prints it.
    ///
    /// ```swift
    /// try printTeamGoal(client)  // "Sarge: I'm gonna camp for 597 secs"
    /// ```
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when a name can't be read.
    mutating func printTeamGoal(_ client: Int) throws(EngineError) {
        let name = try clientName(client, capacity: Self.nameCapacity)
        let now = bots.floatTime
        let state = bots.states[client]
        let seconds = state.team.goalTime - now
        let goal: String
        switch state.team.longTermGoal {
        case .teamHelp: goal = "help a team mate"
        case .teamAccompany: goal = "accompany a team mate"
        case .getFlag: goal = "get the flag"
        case .rushBase: goal = "rush to the base"
        case .returnFlag: goal = "try to return the flag"
        case .defendKeyArea: goal = "defend a key area"
        case .getItem: goal = "get an item"
        case .kill: goal = "kill someone"
        case .camp, .campOrder: goal = "camp"
        case .patrol: goal = "patrol"
        default:
            if state.timers.ctfRoam > now {
                let roam = state.timers.ctfRoam - now
                try botPrint(.message, "%s: I'm gonna roam for %1.0f secs\n", .string(name), .float(roam))
            } else {
                try botPrint(.message, "%s: I've got a regular goal\n", .string(name))
            }
            return
        }
        try botPrint(.message, "%s: I'm gonna \(goal) for %1.0f secs\n", .string(name), .float(seconds))
    }
}
