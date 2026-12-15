// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3TestSupport
import Quake3VM
import Synchronization
import Testing

@testable import Quake3Server

extension ClientReplay {
    /// Runs one of the steps that type at the server's console: an operator's command, a command only the game
    /// module knows, or the commands the game module queued.
    ///
    /// - Parameter step: The step.
    /// - Throws: `EngineError` when the server fails, and other errors when a packet makes no sense.
    mutating func runConsoleStep(_ step: ReferenceTrace.Step) throws {
        let player = step.number(0)
        switch step.verb {
        case "operator":
            let frameTime = spawn.frameTime
            let line = CommandArguments(tokenizing: step.field(1))
            guard try withServer({ try $0.execute(line, frameTime: frameTime) }) else {
                Issue.record("Not a server command: \(step)")
                return
            }
            try deliver(to: player)
        case "gamecommand":
            // A console line only the game module knows, as `SV_GameCommand` offers it.
            let line = CommandArguments(tokenizing: step.field(1))
            guard try withServer({ try $0.runGameCommand(line) }) else {
                Issue.record("Not a game command: \(step)")
                return
            }
            try deliver(to: player)
        case "execute":
            try executeQueuedCommands()
            try deliver(to: player)
        default: Issue.record("Unknown step \(step)")
        }
    }

    /// Runs the console commands the game module queued, as the engine's command buffer would.
    ///
    /// - Throws: `EngineError` when the server fails.
    private mutating func executeQueuedCommands() throws {
        let frameTime = spawn.frameTime
        for command in try withServer({ $0.takeConsoleCommands() }) {
            for line in command.text.split(whereSeparator: { $0 == "\n" || $0 == ";" }) {
                let arguments = CommandArguments(tokenizing: String(line))
                // A variable's name with a value sets it, as the console does (`Cvar_Command`).
                if arguments.count == 2, try withServer({ $0.variables.handle(of: arguments[0]) != nil }) {
                    _ = try withServer { try $0.variables.set(arguments[0], to: arguments[1], by: .player) }
                    continue
                }
                guard try withServer({ try $0.execute(arguments, frameTime: frameTime) }) else {
                    Issue.record("Not a server command: \(line)")
                    continue
                }
            }
        }
    }
}
