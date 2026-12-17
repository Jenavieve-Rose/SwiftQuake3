// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3VM

extension GameClient {
    /// The size of a string of the menus' `uiClientState_t`.
    static let clientStateTextSize = 1024

    /// Answers a user interface call (`CL_UISystemCalls`, `cl_ui.c`).
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The user interface's memory.
    /// - Returns: The call's answer.
    /// - Throws: `EngineError` when the call stops the level; `VMError.Reason` for an address outside the memory.
    func perform(_ call: UserInterfaceImport, _ arguments: SystemCallArguments, in memory: inout VMMemory) throws
        -> Int32
    {
        switch call {
        case .error, .print, .milliseconds, .setVariable, .variableValue, .variableText, .setVariableValue,
            .resetVariable, .createVariable, .variableInformation, .argumentCount, .argument, .executeText,
            .registerVariable, .updateVariable, .memoryRemaining, .realTime:
            return try performVariableCall(call, arguments, in: &memory)
        case .openFile, .readFile, .writeFile, .closeFile, .listFiles, .seekFile:
            return try performUserInterfaceFileCall(call, arguments, in: &memory)
        case .registerModel, .registerSkin, .registerShaderWithoutMipmaps, .clearScene, .addEntity, .addPolygon,
            .addLight, .renderScene, .setColour, .drawStretchPicture, .interpolateTag, .modelBounds, .registerFont,
            .remapShader:
            return try performUserInterfaceRendererCall(call, arguments, in: &memory)
        case .registerSound, .startLocalSound, .stopBackgroundTrack, .startBackgroundTrack:
            return try performUserInterfaceSoundCall(call, arguments, in: &memory)
        case .keyName, .keyBinding, .setKeyBinding, .isKeyDown, .isOverstriking, .setOverstriking, .keyCatchers,
            .setKeyCatchers, .clipboard, .clearKeyStates, .updateScreen:
            return try performKeyCall(call, arguments, in: &memory)
        case .rendererConfiguration, .clientState, .configurationString, .cdKey, .setCDKey, .verifyCDKey,
            .setPunkBusterStatus, .loadModel:
            return try performClientCall(call, arguments, in: &memory)
        case .pingQueueCount, .clearPing, .ping, .pingInformation, .serverCount, .serverAddress, .serverInformation,
            .markServerVisible, .updateVisiblePings, .resetPings, .loadCachedServers, .saveCachedServers,
            .addServer, .removeServer, .serverStatus, .serverPing, .isServerVisible, .compareServers:
            return try performServerListCall(call, arguments, in: &memory)
        case .addGlobalDefine, .loadSource, .freeSource, .readToken, .sourceFileAndLine:
            return try performScriptCall(
                Int(call.rawValue - UserInterfaceImport.addGlobalDefine.rawValue), arguments, in: &memory)
        case .playCinematic, .stopCinematic, .runCinematic, .drawCinematic, .setCinematicExtents:
            let first = UserInterfaceImport.playCinematic.rawValue
            return try performCinematicCall(
                Int(call.rawValue - first), fromUserInterface: true, arguments, in: memory)
        }
    }

    /// Answers the user interface's calls of variables, the command's words, console text and the clock.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The user interface's memory.
    /// - Returns: The call's answer.
    /// - Throws: `EngineError` when the call stops the level; `VMError.Reason` for an address outside the memory.
    private func performVariableCall(
        _ call: UserInterfaceImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        switch call {
        case .error: throw EngineError.drop(try arguments.string(0, in: memory))
        case .print: print(try arguments.string(0, in: memory))
        case .milliseconds: return environment.milliseconds()
        case .setVariable: try setVariable(try arguments.string(0, in: memory), to: try arguments.string(1, in: memory))
        case .variableValue: return Int32(bitPattern: variables.number(try arguments.string(0, in: memory)).bitPattern)
        case .variableText:
            try memory.writeString(
                variables.string(try arguments.string(0, in: memory)), at: try arguments.address(1, in: memory),
                capacity: arguments.count(2, in: memory))
        case .setVariableValue:
            _ = try variables.set(try arguments.string(0, in: memory), to: arguments.float(1, in: memory))
            shell.printVariableNotices()
        case .resetVariable:
            variables.reset(try arguments.string(0, in: memory))
            shell.printVariableNotices()
        case .createVariable:
            let flags = ConsoleVariableFlags(rawValue: UInt32(bitPattern: arguments.integer(2, in: memory)))
            try variables.register(
                try arguments.string(0, in: memory), defaultValue: try arguments.string(1, in: memory), flags: flags)
            shell.printVariableNotices()
        case .variableInformation:
            let flags = ConsoleVariableFlags(rawValue: UInt32(bitPattern: arguments.integer(0, in: memory)))
            let information = variables.infoString(of: flags, size: .standard)
            try memory.writeString(
                information.text, at: try arguments.address(1, in: memory), capacity: arguments.count(2, in: memory))
        case .argumentCount: return Int32(self.arguments.count)
        case .argument:
            try memory.writeString(
                argument(arguments.integer(0, in: memory)), at: try arguments.address(1, in: memory),
                capacity: arguments.count(2, in: memory))
        case .executeText:
            try executeText(try arguments.string(1, in: memory), timing: arguments.integer(0, in: memory))
        case .registerVariable:
            try registerVariable(
                at: arguments.optionalAddress(0, in: memory), name: try arguments.string(1, in: memory),
                defaultValue: try arguments.string(2, in: memory), flags: arguments.integer(3, in: memory),
                in: &memory)
        case .updateVariable: try updateVariable(at: try arguments.address(0, in: memory), in: &memory)
        case .memoryRemaining: return Self.memoryRemaining
        case .realTime: return try writeRealTime(at: arguments.optionalAddress(0, in: memory), in: &memory)
        default: break
        }
        return 0
    }

    /// Runs or queues console text for a module (`Cbuf_ExecuteText`, `cmd.c`).
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - timing: 0 to run it now (or the whole buffer, for empty text), 1 to put it first in the buffer, 2 to add
    ///     it at the end.
    /// - Throws: `EngineError.fatal(_:)` for another timing; `EngineError` when a command fails.
    func executeText(_ text: String, timing: Int32) throws(EngineError) {
        switch timing {
        case 0:
            if text.isEmpty { try shell.executeCommandBuffer() } else { try shell.executeNow(text) }
        case 1: shell.insertCommandText(text)
        case 2: shell.addCommandText(text)
        default: throw .fatal("Cbuf_ExecuteText: bad exec_when")
        }
    }

    /// Answers the user interface's calls of files.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The user interface's memory.
    /// - Returns: The call's answer.
    /// - Throws: `EngineError` for a bad handle or mode; `VMError.Reason` for an address outside the memory.
    private func performUserInterfaceFileCall(
        _ call: UserInterfaceImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        switch call {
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
        case .listFiles:
            return try listFiles(
                in: try arguments.string(0, in: memory), extension: try arguments.string(1, in: memory),
                into: try arguments.address(2, in: memory), size: arguments.count(3, in: memory), in: &memory)
        case .seekFile:
            return try seekFile(
                arguments.integer(0, in: memory), to: arguments.count(1, in: memory),
                from: arguments.integer(2, in: memory))
        default: break
        }
        return 0
    }

    /// Answers the user interface's calls of the renderer.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The user interface's memory.
    /// - Returns: The call's answer.
    /// - Throws: `VMError.Reason` for an address outside the memory.
    private func performUserInterfaceRendererCall(
        _ call: UserInterfaceImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        let shared: ClientGameImport
        switch call {
        case .registerModel: shared = .registerModel
        case .registerSkin: shared = .registerSkin
        case .registerShaderWithoutMipmaps: shared = .registerShaderWithoutMipmaps
        case .clearScene: shared = .clearScene
        case .addEntity: shared = .addEntity
        case .addPolygon: shared = .addPolygon
        case .addLight: shared = .addLight
        case .renderScene: shared = .renderScene
        case .setColour: shared = .setColour
        case .drawStretchPicture: shared = .drawStretchPicture
        case .modelBounds: shared = .modelBounds
        case .remapShader: shared = .remapShader
        case .interpolateTag:
            // id's user interface call gives nothing back.
            _ = try performRendererCall(.interpolateTag, arguments, in: &memory)
            return 0
        case .registerFont:
            let font = renderer.registerFont(
                named: try arguments.string(0, in: memory), pointSize: arguments.integer(1, in: memory))
            if let font { try memory.writeBytes(font, at: try arguments.address(2, in: memory)) }
            return 0
        default: return 0
        }
        return try performRendererCall(shared, arguments, in: &memory)
    }

    /// Answers the user interface's calls of the sound system.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The user interface's memory.
    /// - Returns: The call's answer.
    /// - Throws: `EngineError` when the sound system stops the game; `VMError.Reason` for an address outside the
    ///   memory.
    private func performUserInterfaceSoundCall(
        _ call: UserInterfaceImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        switch call {
        case .registerSound: return try performSoundCall(.registerSound, arguments, in: &memory)
        case .startLocalSound: return try performSoundCall(.startLocalSound, arguments, in: &memory)
        case .stopBackgroundTrack: return try performSoundCall(.stopBackgroundTrack, arguments, in: &memory)
        case .startBackgroundTrack: return try performSoundCall(.startBackgroundTrack, arguments, in: &memory)
        default: return 0
        }
    }
}
