// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Registers every variable of the table and checks the game type (`G_RegisterCvars`, `g_main.c`).
    ///
    /// The retail module has no team-shader variables, so `G_RemapTeamShaders` does nothing here.
    ///
    /// - Throws: `EngineError` when the engine can't make a variable.
    mutating func registerVariables() throws(EngineError) {
        for (row, entry) in GameVariableRow.table.enumerated() {
            let copy = try services.registerVariable(
                named: entry.name, defaultValue: entry.defaultValue, flags: entry.flags)
            if let setting = entry.setting {
                settings[setting.rawValue] = copy
                seenModificationCounts[row] = copy.modificationCount
            }
        }
        let gameType = variable(.gameType).integer
        if gameType < 0 || gameType >= GameType.allCases.count {
            print("g_gametype %i is out of range, defaulting to 0\n", .integer(gameType))
            try services.setVariable("g_gametype", to: "0")
        }
        level.warmUpModificationCount = variable(.warmUp).modificationCount
    }

    /// Brings every copy up to date and tells every client of a change to a tracked variable
    /// (`G_UpdateCvars`, `g_main.c`).
    ///
    /// - Throws: `EngineError` when a copy can't be updated.
    mutating func updateVariables() throws(EngineError) {
        for (row, entry) in GameVariableRow.table.enumerated() {
            guard let setting = entry.setting else { continue }
            try services.update(&settings[setting.rawValue])
            let copy = settings[setting.rawValue]
            guard seenModificationCounts[row] != copy.modificationCount else { continue }
            seenModificationCounts[row] = copy.modificationCount
            if entry.isTracked {
                let text = QVMFormat.format(
                    "print \"Server: %s changed to %s\n\"", .string(entry.name), .string(copy.text))
                try services.sendServerCommand(text, to: nil, in: &self)
            }
        }
    }

    /// Sets `g_needpass` when `g_password` changes (`CheckCvars`, `g_main.c`).
    ///
    /// A password of `none`, in any case, is no password.
    ///
    /// - Throws: `EngineError` when the variable can't be set.
    mutating func checkVariables() throws(EngineError) {
        let password = variable(.password)
        guard password.modificationCount != lastPasswordModificationCount else { return }
        lastPasswordModificationCount = password.modificationCount
        let isNeeded = !password.text.isEmpty && !password.text.matchesIgnoringCase("none")
        try services.setVariable("g_needpass", to: isNeeded ? "1" : "0")
    }
}
