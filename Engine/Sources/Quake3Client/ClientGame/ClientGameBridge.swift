// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3VM

/// The answers to the cgame's system calls (`CL_CgameSystemCalls`, `cl_cgame.c`).
///
/// The client makes one when it first loads the cgame and hands it to the machine as its handler. Each call
/// goes first to `SharedSystemCall`, then to a ``ClientGameImport`` case, whose switch has no default, so a call
/// added to the enum must be answered here. A number neither knows stops the level, as id's
/// `Bad cgame system trap` does.
///
/// The bridge holds its client weakly: the client owns the bridge.
///
/// ```swift
/// let bridge = ClientGameBridge(client: client)
/// try machine.load(program, from: "vm/cgame.qvm", handler: bridge, execution: .interpreted)
/// ```
final class ClientGameBridge: SystemCallHandler {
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
    ///   - machine: The cgame.
    /// - Returns: The call's answer.
    /// - Throws: `VMError.Reason`: an address outside the memory, or a host error that stops the level.
    func perform(
        _ number: Int32, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
    ) throws(VMError.Reason) -> Int32 {
        if let call = SharedSystemCall(number: number, in: .clientGame) {
            return try call.perform(arguments, in: &machine.memory)
        }
        guard let call = ClientGameImport(rawValue: number), call != .loadModel, let client else {
            throw .host(.drop("Bad cgame system trap: \(number)"))
        }
        do {
            guard call == .updateScreen else { return try client.perform(call, arguments, in: &machine.memory) }
            // Drawing the screen while the cgame loads calls the cgame again, through this machine.
            try client.updateScreen { module, command, values throws(EngineError) in
                guard module == .clientGame else { return try client.callModule(module, command, values) }
                return try GameClient.call(&machine, command, values).get()
            }
            return 0
        } catch let error as VMError.Reason {
            throw error
        } catch let error as EngineError {
            throw .host(error)
        } catch {
            throw .host(.drop("\(error)"))
        }
    }
}

extension GameClient {
    /// Answers a cgame call that isn't shared with the other modules (`CL_CgameSystemCalls`, `cl_cgame.c`).
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The cgame's memory.
    /// - Returns: The call's answer.
    /// - Throws: `EngineError` when the call stops the level; `VMError.Reason` for an address outside the memory.
    func perform(_ call: ClientGameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory) throws
        -> Int32
    {
        switch call {
        case .print, .error, .milliseconds, .registerVariable, .updateVariable, .setVariable, .variableText,
            .argumentCount, .argument, .argumentsText, .openFile, .readFile, .writeFile, .closeFile, .seekFile,
            .addConsoleCommand, .addCommand, .removeCommand, .sendClientCommand, .updateScreen, .realTime,
            .snapVector, .memoryRemaining, .isKeyDown, .keyCatchers, .setKeyCatchers, .keyBoundTo:
            return try performConsoleCall(call, arguments, in: &memory)
        case .loadMap, .inlineModelCount, .inlineModel, .loadModel, .temporaryBox, .temporaryCapsule, .pointContents,
            .transformedPointContents, .boxTrace, .capsuleTrace, .transformedBoxTrace, .transformedCapsuleTrace:
            return try performCollisionCall(call, arguments, in: &memory)
        case .markFragments, .loadWorld, .registerModel, .registerSkin, .registerShader,
            .registerShaderWithoutMipmaps, .registerFont, .clearScene, .addEntity, .addPolygon, .addPolygons,
            .lightForPoint, .addLight, .addAdditiveLight, .renderScene, .setColour, .drawStretchPicture,
            .modelBounds, .interpolateTag, .remapShader, .entityToken, .isInPotentiallyVisibleSet:
            return try performRendererCall(call, arguments, in: &memory)
        case .startSound, .startLocalSound, .clearLoopingSounds, .addLoopingSound, .addRealLoopingSound,
            .stopLoopingSound, .updateEntityPosition, .respatialize, .registerSound, .startBackgroundTrack,
            .stopBackgroundTrack:
            return try performSoundCall(call, arguments, in: &memory)
        case .rendererConfiguration, .gameState, .currentSnapshotNumber, .snapshot, .serverCommand,
            .currentCommandNumber, .userCommand, .setUserCommandValue:
            return try performStateCall(call, arguments, in: &memory)
        case .addGlobalDefine, .loadSource, .freeSource, .readToken, .sourceFileAndLine:
            return try performScriptCall(call, arguments, in: &memory)
        case .playCinematic, .stopCinematic, .runCinematic, .drawCinematic, .setCinematicExtents:
            return performCinematicCall(call, arguments, in: memory)
        }
    }

    /// Answers the cgame's calls of the console, files and keys.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The cgame's memory.
    /// - Returns: The call's answer.
    /// - Throws: `EngineError` when the call stops the level; `VMError.Reason` for an address outside the memory.
    private func performConsoleCall(
        _ call: ClientGameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        switch call {
        case .print: print(try arguments.string(0, in: memory))
        case .error: throw EngineError.drop(try arguments.string(0, in: memory))
        case .milliseconds: return environment.milliseconds()
        case .registerVariable:
            try registerVariable(
                at: arguments.optionalAddress(0, in: memory), name: try arguments.string(1, in: memory),
                defaultValue: try arguments.string(2, in: memory), flags: arguments.integer(3, in: memory),
                in: &memory)
        case .updateVariable: try updateVariable(at: try arguments.address(0, in: memory), in: &memory)
        case .setVariable: try setVariable(try arguments.string(0, in: memory), to: try arguments.string(1, in: memory))
        case .variableText:
            try memory.writeString(
                variables[try arguments.string(0, in: memory)]?.value ?? "",
                at: try arguments.address(1, in: memory), capacity: arguments.count(2, in: memory))
        case .argumentCount: return Int32(self.arguments.count)
        case .argument:
            try memory.writeString(
                argument(arguments.integer(0, in: memory)), at: try arguments.address(1, in: memory),
                capacity: arguments.count(2, in: memory))
        case .argumentsText:
            try memory.writeString(
                self.arguments.joined(from: 1), at: try arguments.address(0, in: memory),
                capacity: arguments.count(1, in: memory))
        case .openFile:
            return try openFile(
                try arguments.string(0, in: memory), at: arguments.optionalAddress(1, in: memory),
                mode: arguments.integer(2, in: memory), in: &memory)
        case .readFile:
            try readFile(
                arguments.count(1, in: memory), from: arguments.integer(2, in: memory),
                into: try arguments.address(0, in: memory), in: &memory)
        case .writeFile:
            try writeFile(
                arguments.count(1, in: memory), from: try arguments.address(0, in: memory),
                to: arguments.integer(2, in: memory), in: memory)
        case .closeFile: files.close(.init(rawValue: arguments.integer(0, in: memory)))
        case .seekFile:
            return try seekFile(
                arguments.integer(0, in: memory), to: arguments.count(1, in: memory),
                from: arguments.integer(2, in: memory))
        default: return try performCommandCall(call, arguments, in: &memory)
        }
        return 0
    }

    /// Answers the cgame's calls of commands, the screen, the clock and keys.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The cgame's memory.
    /// - Returns: The call's answer.
    /// - Throws: `EngineError` when the call stops the level; `VMError.Reason` for an address outside the memory.
    private func performCommandCall(
        _ call: ClientGameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        switch call {
        case .addConsoleCommand: shell.addCommandText(try arguments.string(0, in: memory))
        case .addCommand: addClientGameCommand(try arguments.string(0, in: memory))
        case .removeCommand: commands.remove(try arguments.string(0, in: memory))
        case .sendClientCommand: try addReliableCommand(try arguments.string(0, in: memory))
        case .updateScreen: try updateScreen(calling: callModule)
        case .realTime: return try writeRealTime(at: arguments.optionalAddress(0, in: memory), in: &memory)
        case .snapVector:
            let address = try arguments.address(0, in: memory)
            let vector = try memory.vector(at: address)
            try memory.writeVector(
                Vector3(
                    vector.x.rounded(.toNearestOrEven), vector.y.rounded(.toNearestOrEven),
                    vector.z.rounded(.toNearestOrEven)), at: address)
        case .memoryRemaining: return Self.memoryRemaining
        case .isKeyDown:
            let key = arguments.integer(0, in: memory)
            return (0...255).contains(key) && keys.isDown(KeyCode(rawValue: UInt8(key))) ? 1 : 0
        case .keyCatchers: return keyCatchers.rawValue
        case .setKeyCatchers: keyCatchers = KeyCatchers(rawValue: arguments.integer(0, in: memory))
        case .keyBoundTo:
            return bindings.firstKey(boundTo: try arguments.string(0, in: memory)).map { Int32($0.rawValue) } ?? -1
        default: break
        }
        return 0
    }

    /// Answers the cgame's calls of the script parser, which arrives with the bot library in Phase 14.
    ///
    /// Retail `cgame` never makes them: only Team Arena's menus parse scripts.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The cgame's memory.
    /// - Returns: Never.
    /// - Throws: `EngineError.drop(_:)` naming the phase.
    private func performScriptCall(
        _ call: ClientGameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        throw EngineError.drop("The script parser comes with the bot library in Phase 14: cgame call \(call)")
    }

    /// Answers the cgame's calls of cinematics, which arrive in Phase 12; until then there is none to play.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The cgame's memory.
    /// - Returns: -1 for a cinematic that can't start, 0 otherwise.
    private func performCinematicCall(
        _ call: ClientGameImport, _ arguments: SystemCallArguments, in memory: borrowing VMMemory
    ) -> Int32 {
        call == .playCinematic ? -1 : 0
    }
}
