// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3VM

/// The cgame the client runs: the retail bytecode or the native Swift port (design doc D-5).
///
/// `vm_cgame` chooses: 0 is the native module, 1 and 2 the bytecode interpreted or translated; a pure server
/// always gets the translated bytecode. The client calls both the way it calls a machine, with an export's number
/// and its arguments (``LoadedClientGame/call(_:_:_:)``), so the screen, the console and the demo player don't
/// know which runs.
///
/// ```swift
/// clientGame = .native(NativeClientGame(services: NativeClientGameServices(client: self)))
/// let answer = LoadedClientGame.call(&game, ClientGameExport.drawActiveFrame.rawValue, [time, 0, 1])
/// ```
enum LoadedClientGame: ~Copyable {
    /// The retail bytecode, interpreted or translated.
    case bytecode(VirtualMachine)

    /// The native port.
    case native(NativeClientGame)

    /// The bytecode's summary for `vminfo`, or `nil` for the native module.
    var summary: VMSummary? {
        switch self {
        case .bytecode(let machine): machine.summary
        case .native: nil
        }
    }

    /// Calls the module with an export's number and arguments, and keeps the result, so that the module can be
    /// put back before an error goes on.
    ///
    /// - Parameters:
    ///   - game: The module.
    ///   - command: The export's number (`cgameExport_t`).
    ///   - arguments: The export's arguments.
    /// - Returns: The module's answer, or the error.
    static func call(_ game: inout LoadedClientGame, _ command: Int32, _ arguments: [Int32]) -> Result<
        Int32, EngineError
    > {
        switch consume game {
        case .bytecode(var machine):
            let result = GameClient.call(&machine, command, arguments)
            game = .bytecode(machine)
            return result
        case .native(var module):
            let result = callNative(&module, command, arguments)
            game = .native(module)
            return result
        }
    }

    /// Calls a native module with an export's number and arguments, as `vmMain` dispatches them
    /// (`vmMain`, `cg_main.c`).
    ///
    /// An unknown number is an error, as `CG_Error( "vmMain: unknown command %i" )` is.
    ///
    /// - Parameters:
    ///   - module: The module.
    ///   - command: The export's number.
    ///   - arguments: The export's arguments; missing ones read as 0.
    /// - Returns: The module's answer, or the error.
    static func callNative<Module: ClientGameModule & ~Copyable>(
        _ module: inout Module, _ command: Int32, _ arguments: [Int32]
    ) -> Result<Int32, EngineError> {
        func argument(_ index: Int) -> Int32 { index < arguments.count ? arguments[index] : 0 }
        do throws(EngineError) {
            switch ClientGameExport(rawValue: command) {
            case .initialise:
                try module.initialise(
                    serverMessageNumber: argument(0), serverCommandSequence: argument(1), clientNumber: argument(2))
            case .shutdown: try module.shutDown()
            case .consoleCommand: return .success(try module.consoleCommand() ? 1 : 0)
            case .drawActiveFrame:
                try module.drawActiveFrame(
                    serverTime: argument(0), stereoView: argument(1), isDemoPlayback: argument(2) != 0)
            case .crosshairPlayer: return .success(module.crosshairPlayer())
            case .lastAttacker: return .success(module.lastAttacker())
            case .keyEvent: module.keyEvent(argument(0), isDown: argument(1) != 0)
            case .mouseEvent: module.mouseEvent(x: argument(0), y: argument(1))
            case .eventHandling: module.eventHandling(argument(0))
            case nil: throw .drop("vmMain: unknown command \(command)")
            }
            return .success(0)
        } catch {
            return .failure(error)
        }
    }
}
