// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Giving many variables their reset values at once.
extension ConsoleVariables {
    /// Gives every cheat variable its reset value (`Cvar_SetCheatState`).
    ///
    /// The client does this when it joins a server that doesn't allow cheats.
    ///
    /// ```swift
    /// if variables.integer("sv_cheats") == 0 { variables.resetCheats() }
    /// ```
    public mutating func resetCheats() {
        for position in slots.indices {
            guard let variable = slots[position], variable.flags.contains(.cheat) else { continue }
            slots[position]?.latchedValue = nil
            change(position, named: variable.name, to: variable.resetValue, by: .engine)
        }
    }

    /// Gives every variable its reset value and removes those the player made (`Cvar_Restart_f`).
    ///
    /// Variables that are read-only, set at startup or marked ``ConsoleVariableFlags/noRestart`` stay as they
    /// are, because modules talk to each other through them.
    ///
    /// ```swift
    /// variables.restart()
    /// ```
    public mutating func restart() {
        for position in slots.indices {
            guard let variable = slots[position],
                variable.flags.isDisjoint(with: [.readOnly, .initialisation, .noRestart])
            else { continue }
            if variable.flags.contains(.userCreated) {
                slots[position] = nil
                positions[variable.name.lowercasedASCII] = nil
            } else {
                change(position, named: variable.name, to: variable.resetValue, by: .engine)
            }
        }
    }
}
