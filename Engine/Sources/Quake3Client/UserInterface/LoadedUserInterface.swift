// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3VM

/// The user interface the client runs: the retail bytecode or the native Swift port of `q3_ui` (design doc D-5).
///
/// `vm_ui` chooses: 0 is the native module, 1 and 2 the bytecode interpreted or translated; a pure server always
/// gets the translated bytecode. The client calls both the way it calls a machine, with an export's number and its
/// arguments (``LoadedUserInterface/call(_:_:_:)``), so the screen, the keys and the console don't know which runs.
///
/// ```swift
/// userInterface = .native(NativeUserInterface(services: NativeUserInterfaceServices(client: self)))
/// let answer = LoadedUserInterface.call(&menus, UserInterfaceExport.refresh.rawValue, [realTime])
/// ```
enum LoadedUserInterface: ~Copyable {
    /// The retail bytecode, interpreted or translated.
    case bytecode(VirtualMachine)

    /// The native port.
    case native(NativeUserInterface)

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
    ///   - menus: The module.
    ///   - command: The export's number (`uiExport_t`).
    ///   - arguments: The export's arguments.
    /// - Returns: The module's answer, or the error.
    static func call(_ menus: inout LoadedUserInterface, _ command: Int32, _ arguments: [Int32]) -> Result<
        Int32, EngineError
    > {
        switch consume menus {
        case .bytecode(var machine):
            let result = GameClient.call(&machine, command, arguments)
            menus = .bytecode(machine)
            return result
        case .native(var module):
            let result = callNative(&module, command, arguments)
            menus = .native(module)
            return result
        }
    }

    /// Calls a native module with an export's number and arguments, as `vmMain` dispatches them
    /// (`vmMain`, `q3_ui/ui_main.c`).
    ///
    /// An unknown number answers -1, as id's `vmMain` does.
    ///
    /// - Parameters:
    ///   - module: The module.
    ///   - command: The export's number.
    ///   - arguments: The export's arguments; missing ones read as 0.
    /// - Returns: The module's answer, or the error.
    static func callNative<Module: UserInterfaceModule & ~Copyable>(
        _ module: inout Module, _ command: Int32, _ arguments: [Int32]
    ) -> Result<Int32, EngineError> {
        func argument(_ index: Int) -> Int32 { index < arguments.count ? arguments[index] : 0 }
        do throws(EngineError) {
            switch UserInterfaceExport(rawValue: command) {
            case .getVersion: return .success(module.version())
            case .initialise: try module.initialise(isConnecting: argument(0) != 0)
            case .shutdown: module.shutDown()
            case .keyEvent: try module.keyEvent(argument(0), isDown: argument(1) != 0)
            case .mouseEvent: try module.mouseEvent(x: argument(0), y: argument(1))
            case .refresh: try module.refresh(time: argument(0))
            case .isFullscreen: return .success(module.isFullscreen() ? 1 : 0)
            case .setActiveMenu: try module.setActiveMenu(argument(0))
            case .consoleCommand: return .success(try module.consoleCommand(time: argument(0)) ? 1 : 0)
            case .drawConnectScreen: try module.drawConnectScreen(isOverlay: argument(0) != 0)
            case .hasUniqueCDKey: return .success(module.hasUniqueCDKey() ? 1 : 0)
            case nil: return .success(-1)
            }
            return .success(0)
        } catch {
            return .failure(error)
        }
    }
}
