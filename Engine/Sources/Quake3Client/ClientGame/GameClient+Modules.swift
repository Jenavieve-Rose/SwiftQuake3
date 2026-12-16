// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3VM

/// A way to call the cgame or the user interface: the client's own machine, or one that is running a system call
/// and lends itself for a call from inside it.
///
/// id's modules call each other again from inside: the cgame asks for the screen to be drawn while it loads, and
/// drawing the screen calls the cgame. A running machine is not in its property, so the system call that runs
/// passes a caller that reaches it through its `inout` parameter.
typealias ModuleCaller = (VMModule, Int32, [Int32]) throws(EngineError) -> Int32

extension GameClient {
    /// The room a module is told is left on the hunk: what id's default 56 MB hunk has after a map is loaded.
    static let memoryRemaining: Int32 = 32 * 1024 * 1024

    /// The version of the user interface's interface (`UI_API_VERSION`).
    static let userInterfaceVersion: Int32 = 6

    /// The version of the older interface that 1.32 still runs (`UI_OLD_API_VERSION`).
    static let oldUserInterfaceVersion: Int32 = 4

    /// Calls a module through the client's own machine (`VM_Call`).
    ///
    /// The machine is out of its property while the call runs. A module that isn't loaded answers 0.
    ///
    /// - Parameters:
    ///   - module: The module.
    ///   - command: What the module is to do.
    ///   - arguments: The command's arguments.
    /// - Returns: The module's answer.
    /// - Throws: `EngineError` when the module fails.
    func callModule(_ module: VMModule, _ command: Int32, _ arguments: [Int32]) throws(EngineError) -> Int32 {
        switch module {
        case .clientGame:
            guard var game = clientGame.take() else { return 0 }
            let result = LoadedClientGame.call(&game, command, arguments)
            if clientGame == nil { clientGame = consume game }
            return try result.get()
        case .userInterface:
            guard var menus = userInterface.take() else { return 0 }
            let result = LoadedUserInterface.call(&menus, command, arguments)
            if userInterface == nil { userInterface = consume menus }
            return try result.get()
        default: return 0
        }
    }

    /// Calls a machine and keeps the result, so that the machine can be put back before an error goes on.
    ///
    /// - Parameters:
    ///   - machine: The machine.
    ///   - command: What the module is to do.
    ///   - arguments: The command's arguments.
    /// - Returns: The module's answer, or the error as an `EngineError`.
    static func call(_ machine: inout VirtualMachine, _ command: Int32, _ arguments: [Int32]) -> Result<
        Int32, EngineError
    > {
        do throws(VMError) {
            return .success(try machine.call(command, arguments: arguments))
        } catch {
            return .failure(error.engineError)
        }
    }

    /// Calls the cgame (`VM_Call( cgvm, … )`).
    ///
    /// - Parameters:
    ///   - export: The call.
    ///   - arguments: Its arguments.
    /// - Returns: The cgame's answer, or 0 when it isn't loaded.
    /// - Throws: `EngineError` when the cgame fails.
    @discardableResult
    func callClientGame(_ export: ClientGameExport, _ arguments: Int32...) throws(EngineError) -> Int32 {
        try callModule(.clientGame, export.rawValue, arguments)
    }

    /// Calls the user interface (`VM_Call( uivm, … )`).
    ///
    /// - Parameters:
    ///   - export: The call.
    ///   - arguments: Its arguments.
    /// - Returns: The user interface's answer, or 0 when it isn't loaded.
    /// - Throws: `EngineError` when the user interface fails.
    @discardableResult
    func callUserInterface(_ export: UserInterfaceExport, _ arguments: Int32...) throws(EngineError) -> Int32 {
        try callModule(.userInterface, export.rawValue, arguments)
    }

    /// Returns how a module is to run: translated when a pure server asks for it, otherwise as its variable says
    /// (0 native, 1 interpreted, 2 translated).
    ///
    /// - Parameter module: The module.
    /// - Returns: The way it runs.
    private func moduleExecution(_ module: VMModule) -> VMExecution {
        isConnectedToPureServer ? .translated : execution(of: module)
    }

    /// Loads the user interface and starts it for the state the client is in (`CL_InitUI`, `cl_ui.c`).
    ///
    /// `vm_ui 0` runs the native port of `q3_ui` (``LoadedUserInterface/native(_:)``), otherwise the bytecode.
    ///
    /// - Throws: `EngineError.fatal(_:)` when the module can't be loaded; `EngineError.drop(_:)` for a module of
    ///   another version.
    func startUserInterface() throws(EngineError) {
        let execution = moduleExecution(.userInterface)
        if execution == .native {
            userInterface = .native(NativeUserInterface(services: NativeUserInterfaceServices(client: self)))
        } else {
            let bridge = userInterfaceBridge
            guard
                let machine = try VirtualMachine.load(
                    .userInterface, from: files, handler: bridge, execution: execution, translations: translations,
                    print: { [weak self] in self?.print($0) })
            else { throw .fatal("VM_Create on UI failed") }
            userInterface = .bytecode(machine)
        }
        let version = try callUserInterface(.getVersion)
        guard version == Self.oldUserInterfaceVersion || version == Self.userInterfaceVersion else {
            throw .drop("User Interface is version \(version), expected \(Self.userInterfaceVersion)")
        }
        try callUserInterface(.initialise, state >= .authorizing && state < .active ? 1 : 0)
    }

    /// Ends the user interface (`CL_ShutdownUI`, `cl_ui.c`).
    ///
    /// - Throws: `EngineError` when the module fails while it ends.
    func shutdownUserInterface() throws(EngineError) {
        keyCatchers.remove(.userInterface)
        isUserInterfaceStarted = false
        guard userInterface != nil else { return }
        defer { userInterface = nil }
        try callUserInterface(.shutdown)
    }

    /// Loads the cgame and starts it on the level (`CL_InitCGame`, `cl_cgame.c`).
    ///
    /// - Throws: `EngineError` when the cgame can't be loaded or fails.
    func startClientGame() throws(EngineError) {
        let start = environment.milliseconds()
        closeConsole()
        let information = try InfoString(level.gameState.string(at: ConfigurationIndex.serverInformation), size: .big)
        level.mapPath = "maps/\(information.value(forKey: "mapname") ?? "").bsp"
        let execution = moduleExecution(.clientGame)
        if execution == .native {
            clientGame = .native(NativeClientGame(services: NativeClientGameServices(client: self)))
        } else {
            let bridge = clientGameBridge
            guard
                let machine = try VirtualMachine.load(
                    .clientGame, from: files, handler: bridge, execution: execution, translations: translations,
                    print: { [weak self] in self?.print($0) })
            else { throw .drop("VM_Create on cgame failed") }
            clientGame = .bytecode(machine)
        }
        state = .loading
        try callClientGame(
            .initialise, connection.serverMessageSequence, connection.lastExecutedServerCommand,
            connection.clientNumber)
        state = .primed
        let seconds = Double(environment.milliseconds() &- start) / 1000
        print("CL_InitCGame: \(seconds.fixedPointText(fractionDigits: 2, width: 5)) seconds\n")
        renderer.endRegistration()
        console.clearNotify()
    }

    /// Ends the cgame (`CL_ShutdownCGame`, `cl_cgame.c`).
    ///
    /// - Throws: `EngineError` when the module fails while it ends.
    func shutdownClientGame() throws(EngineError) {
        keyCatchers.remove(.game)
        isClientGameStarted = false
        sound.unloadWorld()
        guard clientGame != nil else { return }
        defer { clientGame = nil }
        try callClientGame(.shutdown)
    }

    /// The summaries of the loaded modules, for `vminfo`.
    public var machineSummaries: [VMSummary] {
        var summaries: [VMSummary] = []
        if let summary = clientGame?.summary { summaries.append(summary) }
        if let summary = userInterface?.summary { summaries.append(summary) }
        return summaries
    }
}
