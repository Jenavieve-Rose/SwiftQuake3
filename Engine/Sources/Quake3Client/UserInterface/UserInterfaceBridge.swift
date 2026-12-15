// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3VM

/// The answers to the user interface's system calls (`CL_UISystemCalls`, `cl_ui.c`).
///
/// The client makes one when it first loads the user interface and hands it to the machine as its handler. Each
/// call goes first to `SharedSystemCall`, then to a ``UserInterfaceImport`` case, whose switch has no default.
/// A number neither knows stops the level, as id's `Bad UI system trap` does. The server lists are empty until
/// Phase 15 brings the master servers and pings.
///
/// The bridge holds its client weakly: the client owns the bridge.
///
/// ```swift
/// let bridge = UserInterfaceBridge(client: client)
/// ```
final class UserInterfaceBridge: SystemCallHandler {
    /// The client whose state the calls read and change.
    weak var client: GameClient?

    /// Creates the bridge of a client.
    ///
    /// - Parameter client: The client.
    init(client: GameClient) { self.client = client }

    /// Answers a system call.
    ///
    /// - Parameters:
    ///   - number: The call's number.
    ///   - arguments: The call's arguments.
    ///   - machine: The user interface.
    /// - Returns: The call's answer.
    /// - Throws: `VMError.Reason`: an address outside the memory, or a host error that stops the level.
    func perform(
        _ number: Int32, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
    ) throws(VMError.Reason) -> Int32 {
        if let call = SharedSystemCall(number: number, in: .userInterface) {
            return try call.perform(arguments, in: &machine.memory)
        }
        guard let call = UserInterfaceImport(rawValue: number), call != .loadModel, let client else {
            throw .host(.drop("Bad UI system trap: \(number)"))
        }
        do {
            switch call {
            case .updateScreen:
                try client.updateScreen { module, command, values throws(EngineError) in
                    guard module == .userInterface else { return try client.callModule(module, command, values) }
                    return try GameClient.call(&machine, command, values).get()
                }
                return 0
            case .clearKeyStates:
                try client.clearKeyStates { module, command, values throws(EngineError) in
                    guard module == .userInterface else { return try client.callModule(module, command, values) }
                    return try GameClient.call(&machine, command, values).get()
                }
                return 0
            default: return try client.perform(call, arguments, in: &machine.memory)
            }
        } catch let error as VMError.Reason {
            throw error
        } catch let error as EngineError {
            throw .host(error)
        } catch {
            throw .host(.drop("\(error)"))
        }
    }
}
