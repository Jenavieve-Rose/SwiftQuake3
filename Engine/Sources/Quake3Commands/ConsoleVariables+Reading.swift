// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// Reading variables by name, and packing them for the network.
extension ConsoleVariables {
    /// Returns a variable's value as text (`Cvar_VariableString`, `cvar.c`).
    ///
    /// ```swift
    /// let map = variables.string("mapname")
    /// ```
    ///
    /// - Parameter name: The name, in any case.
    /// - Returns: The value, or an empty text when there is no such variable.
    public func string(_ name: String) -> String { self[name]?.value ?? "" }

    /// Returns a variable's value as a number (`Cvar_VariableValue`, `cvar.c`).
    ///
    /// ```swift
    /// let scale = variables.number("timescale")
    /// ```
    ///
    /// - Parameter name: The name, in any case.
    /// - Returns: The number at the front of the value, or 0.
    public func number(_ name: String) -> Float { self[name]?.number ?? 0 }

    /// Returns a variable's value as a whole number (`Cvar_VariableIntegerValue`, `cvar.c`).
    ///
    /// ```swift
    /// let isDedicated = variables.integer("dedicated") != 0
    /// ```
    ///
    /// - Parameter name: The name, in any case.
    /// - Returns: The whole number at the front of the value, or 0.
    public func integer(_ name: String) -> Int32 { self[name]?.integer ?? 0 }

    /// Packs the variables that have any of some flags (`Cvar_InfoString`, `Cvar_InfoString_Big`, `cvar.c`).
    ///
    /// A variable that can't be packed, because it has a forbidden character or no longer fits, is left out
    /// with a notice.
    ///
    /// ```swift
    /// let userInfo = variables.infoString(of: .userInfo, size: .standard)
    /// ```
    ///
    /// - Parameters:
    ///   - flags: The flags to look for.
    ///   - size: The kind of info string to make.
    /// - Returns: The names and values.
    public mutating func infoString(of flags: ConsoleVariableFlags, size: InfoString.Size) -> InfoString {
        var info = InfoString(size: size)
        for variable in all where !variable.flags.isDisjoint(with: flags) {
            do {
                try info.setValue(variable.value, forKey: variable.name)
            } catch {
                note(error.message)
            }
        }
        return info
    }
}
