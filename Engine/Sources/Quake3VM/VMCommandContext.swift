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
    /// - Throws: `EngineError.fatal` when there is no room for another variable.
    public mutating func registerVMCommands() throws(EngineError) {
        for module in [VMModule.clientGame, .game, .userInterface] {
            try variables.register(module.variableName, defaultValue: "2", flags: .archive)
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
    /// - Parameter module: The module.
    /// - Returns: What its variable says.
    public func execution(of module: VMModule) -> VMExecution {
        VMExecution(variableValue: variables.integer(module.variableName))
    }
}
