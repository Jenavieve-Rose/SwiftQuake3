// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
public import Quake3Foundation

/// A console whose engine runs game modules (`VM_Init`, `vm.c`).
///
/// The engine's host conforms to it and says which machines there are. ``registerVMCommands()`` adds the variables
/// that choose how each module runs, and the commands `vminfo` and `vmprofile`.
///
/// ```swift
/// try host.registerVMCommands()
/// host.addCommandText("vminfo\n")
/// ```
public protocol VMCommandContext: CommandContext {
    /// The machines that are loaded, in the order they were.
    var machineSummaries: [VMSummary] { get }

    /// Returns the profile of the machine that was called last, and begins a new one.
    ///
    /// - Returns: The profile, or `nil` when nothing has been counted yet. The count then begins.
    mutating func takeMachineProfile() -> VMProfile?
}

extension VMCommandContext {
    /// Adds `vm_game`, `vm_cgame`, `vm_ui`, `vminfo` and `vmprofile` (`VM_Init`).
    ///
    /// The three variables start at 0, the native Swift modules (owner's call, 17 December 2026), where id's
    /// started at 2, its compiled code. ``execution(of:)`` still runs the bytecode for a mod.
    ///
    /// - Throws: `EngineError.fatal` when there is no room for another variable.
    public mutating func registerVMCommands() throws(EngineError) {
        for module in [VMModule.clientGame, .game, .userInterface] {
            try variables.register(module.variableName, defaultValue: "0", flags: .archive)
        }
        addCommand("vmprofile") { _, console in
            if let profile = console.takeMachineProfile() { console.print(profile.text) }
        }
        addCommand("vminfo") { _, console in
            console.print("Registered virtual machines:\n" + console.machineSummaries.map(\.text).joined())
        }
    }

    /// Returns how the player wants a module to run.
    ///
    /// The native modules are ports of the base game's own, so a mod (`fs_game` set, *Team Arena* included)
    /// runs its bytecode, translated where there is a translation, when its variable asks for native code.
    ///
    /// ```swift
    /// try variables.set("fs_game", to: "missionpack")
    /// host.execution(of: .userInterface)  // .translated, though vm_ui is 0
    /// ```
    ///
    /// - Parameter module: The module.
    /// - Returns: What its variable says, or ``VMExecution/translated`` in place of native code in a mod.
    public func execution(of module: VMModule) -> VMExecution {
        let chosen = VMExecution(variableValue: variables.integer(module.variableName))
        guard chosen == .native, !variables.string("fs_game").isEmpty else { return chosen }
        return .translated
    }
}
