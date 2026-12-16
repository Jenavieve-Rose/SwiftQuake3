// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3VM

/// The client's answers to the native cgame: the same work as the bytecode's system calls
/// (``ClientGameBridge``), with Swift values in place of the module's memory.
///
/// The native module holds this object for its lifetime, and the client owns the module, so the reference back to
/// the client is `unowned`. Each answer does what the matching `case` of the bytecode's handler does, so a demo
/// gives the same render and sound calls whichever module runs (test T8.7).
///
/// ```swift
/// clientGame = .native(NativeClientGame(services: NativeClientGameServices(client: self)))
/// ```
final class NativeClientGameServices: ClientGameServices {
    /// The client that answers.
    unowned let client: GameClient

    /// Creates the answers of a client.
    ///
    /// - Parameter client: The client, which owns the module that holds this object.
    init(client: GameClient) { self.client = client }

    // MARK: Console

    /// Prints text on the console (`trap_Print`).
    ///
    /// - Parameter text: The text.
    func print(_ text: String) { client.print(text) }

    /// Returns the engine's clock in milliseconds (`trap_Milliseconds`).
    ///
    /// - Returns: The time.
    func milliseconds() -> Int32 { client.environment.milliseconds() }

    /// Registers a console variable and returns the module's copy of it (`trap_Cvar_Register`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - defaultValue: Its value when the user has set none.
    ///   - flags: Its flags.
    /// - Returns: The copy, up to date.
    /// - Throws: `EngineError` when the variable can't be made or its value is too long.
    func registerVariable(
        named name: String, defaultValue: String, flags: ConsoleVariableFlags
    ) throws(EngineError) -> GameVariable {
        let handle = try client.variables.register(name, defaultValue: defaultValue, flags: flags)
        client.shell.printVariableNotices()
        var copy = GameVariable(handle: handle.rawValue)
        try update(&copy)
        return copy
    }

    /// Brings the module's copy of a variable up to date, when it changed since (`trap_Cvar_Update`).
    ///
    /// - Parameter variable: The copy.
    /// - Throws: `EngineError.drop(_:)` when the handle is out of range or the value is too long for the copy.
    func update(_ variable: inout GameVariable) throws(EngineError) {
        let variables = client.variables
        guard variable.handle >= 0, variable.handle < variables.slotCount else {
            throw .drop("Cvar_Update: handle out of range")
        }
        guard let current = variables[ConsoleVariableHandle(rawValue: variable.handle)],
            Int32(truncatingIfNeeded: current.modificationCount) != variable.modificationCount
        else { return }
        let length = current.value.gameBytes.count
        guard length + 1 <= GameClient.variableValueCapacity else {
            throw .drop("Cvar_Update: src \(current.value) length \(length) exceeds MAX_CVAR_VALUE_STRING")
        }
        variable.modificationCount = Int32(truncatingIfNeeded: current.modificationCount)
        variable.value = current.number
        variable.integer = current.integer
        variable.text = current.value
    }

    /// Sets a console variable (`trap_Cvar_Set`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: The new value.
    /// - Throws: `EngineError` when the variable can't be made.
    func setVariable(_ name: String, to value: String) throws(EngineError) { try client.setVariable(name, to: value) }

    /// Returns a console variable's value, empty when there is none (`trap_Cvar_VariableStringBuffer`).
    ///
    /// - Parameter name: The variable's name.
    /// - Returns: The value.
    func variableText(_ name: String) -> String { client.variables[name]?.value ?? "" }

    /// The number of words of the command being run (`trap_Argc`).
    var argumentCount: Int { client.arguments.count }

    /// Returns a word of the command being run, or the empty string past the last (`trap_Argv`).
    ///
    /// - Parameter index: The word's number; 0 is the command's name.
    /// - Returns: The word.
    func argument(_ index: Int) -> String { client.argument(Int32(clamping: index)) }

    /// Returns the words of the command being run after its name, joined by spaces (`trap_Args`).
    ///
    /// - Returns: The words.
    func argumentsText() -> String { client.arguments.joined(from: 1) }

    /// Adds text to the command buffer (`trap_SendConsoleCommand`).
    ///
    /// - Parameter text: The commands.
    func addConsoleText(_ text: String) { client.shell.addCommandText(text) }

    /// Makes a command the module runs complete on the console (`trap_AddCommand`).
    ///
    /// - Parameter name: The command's name.
    func addCommand(_ name: String) { client.addClientGameCommand(name) }

    /// Queues a command for the server (`trap_SendClientCommand`).
    ///
    /// - Parameter text: The command.
    /// - Throws: `EngineError.drop(_:)` when the reliable commands overflow.
    func sendClientCommand(_ text: String) throws(EngineError) { try client.addReliableCommand(text) }

    /// Draws the screen now, calling `module` back for the cgame's part (`trap_UpdateScreen`).
    ///
    /// - Parameter module: The module that is running, which is out of the client's property while it runs.
    /// - Throws: `EngineError` when drawing fails.
    func updateScreen<Module: ClientGameModule & ~Copyable>(in module: inout Module) throws(EngineError) {
        let client = client
        try client.updateScreen { kind, command, values throws(EngineError) in
            guard kind == .clientGame else { return try client.callModule(kind, command, values) }
            return try LoadedClientGame.callNative(&module, command, values).get()
        }
    }

    /// Returns the bytes left for the module, a constant on this engine (`trap_MemoryRemaining`).
    ///
    /// - Returns: The number of bytes.
    func memoryRemaining() -> Int32 { GameClient.memoryRemaining }

    // MARK: Files

    /// Opens a file (`trap_FS_FOpenFile`).
    ///
    /// - Parameters:
    ///   - path: The file's path.
    ///   - mode: What to open it for.
    /// - Returns: The handle and the size in bytes, or `nil` when there is no such file.
    /// - Throws: `EngineError` when no handle is free or the file is damaged.
    func openFile(_ path: String, mode: GameFileMode) throws(EngineError) -> (handle: GameFileHandle, length: Int)? {
        try client.files.open(path, for: mode)
    }

    /// Returns the length of a file, opening and closing it (`trap_FS_FOpenFile` with no handle).
    ///
    /// - Parameter path: The file's path.
    /// - Returns: The length in bytes, or −1 when the file is missing or can't be read.
    func fileLength(_ path: String) -> Int {
        guard let opened = try? client.files.open(path, for: .reading) else { return -1 }
        client.files.close(opened.handle)
        return Int(Int32(truncatingIfNeeded: opened.length))
    }

    /// Reads bytes from a file (`trap_FS_Read`).
    ///
    /// - Parameters:
    ///   - count: The most bytes to read.
    ///   - handle: The file.
    /// - Returns: The bytes read.
    /// - Throws: `EngineError` when the file is damaged.
    func readFile(_ count: Int, from handle: GameFileHandle) throws(EngineError) -> [UInt8] {
        try client.files.read(upTo: count, from: handle)
    }

    /// Closes a file (`trap_FS_FCloseFile`).
    ///
    /// - Parameter handle: The file.
    func closeFile(_ handle: GameFileHandle) { client.files.close(handle) }

    // MARK: Collision

    /// Loads the map's collision model (`trap_CM_LoadMap`).
    ///
    /// - Parameter path: The map's path.
    /// - Throws: `EngineError` when the map can't be read.
    func loadMap(_ path: String) throws(EngineError) {
        try client.world.load(path, from: client.files)
        client.sound.loadWorld(path)
    }

    /// Returns how many models the map has, the world included (`trap_CM_NumInlineModels`).
    ///
    /// - Returns: The number of models, or 0 with no map.
    func inlineModelCount() -> Int32 { Int32(client.world.map?.modelCount ?? 0) }

    /// Returns the clip handle of one of the map's models, which is its number (`trap_CM_InlineModel`).
    ///
    /// - Parameter index: The model's number.
    /// - Returns: The handle.
    /// - Throws: `EngineError.drop(_:)` when the map has no such model.
    func inlineModel(_ index: Int32) throws(EngineError) -> Int32 {
        guard let map = client.world.map, index >= 0, Int(index) < map.modelCount else {
            throw .drop("CM_InlineModel: bad number")
        }
        return index
    }

    /// Returns the clip handle of a box that stands in for an entity (`trap_CM_TempBoxModel`).
    ///
    /// - Parameter bounds: The box.
    /// - Returns: The handle.
    func temporaryBox(_ bounds: Bounds) -> Int32 { client.world.temporaryBox(bounds, isCapsule: false) }

    /// Returns the contents of a model at a point (`trap_CM_PointContents`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - model: The model's clip handle; 0 is the world.
    /// - Returns: The contents.
    /// - Throws: `EngineError.drop(_:)` when no map is loaded or the handle is bad.
    func pointContents(_ point: Vector3, model: Int32) throws(EngineError) -> ContentFlags {
        try loadedMap().contents(at: point, in: try client.world.model(model))
    }

    /// Returns the contents of a model moved to a place, at a point (`trap_CM_TransformedPointContents`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - model: The model's clip handle.
    ///   - origin: Where the model is.
    ///   - angles: How it is turned, in degrees.
    /// - Returns: The contents.
    /// - Throws: `EngineError.drop(_:)` when no map is loaded or the handle is bad.
    func transformedPointContents(
        _ point: Vector3, model: Int32, origin: Vector3, angles: Vector3
    ) throws(EngineError) -> ContentFlags {
        let placement = ModelPlacement(origin: origin, angles: Angles(pitch: angles.x, yaw: angles.y, roll: angles.z))
        return try loadedMap().contents(at: point, in: try client.world.model(model), placement: placement)
    }

    /// Returns where a box moving through a model stops (`trap_CM_BoxTrace` and
    /// `trap_CM_TransformedBoxTrace`).
    ///
    /// - Parameters:
    ///   - start: The box's start.
    ///   - end: The box's end.
    ///   - box: The box around its origin.
    ///   - model: The model's clip handle.
    ///   - mask: What stops the box.
    ///   - placement: Where the model is moved to, or `nil` for where the map has it.
    /// - Returns: The trace.
    /// - Throws: `EngineError.drop(_:)` when no map is loaded or the handle is bad.
    func trace(
        from start: Vector3, to end: Vector3, box: Bounds, model: Int32, mask: ContentFlags,
        placement: ModelPlacement?
    ) throws(EngineError) -> TraceResult {
        let map = try loadedMap()
        var query = TraceQuery(
            start: start, end: end, box: box, shape: .box, mask: mask, model: try client.world.model(model))
        query.placement = placement
        return map.trace(query, using: &client.world.workspace)
    }

    /// Projects a mark onto the world's surfaces (`trap_CM_MarkFragments`).
    ///
    /// - Parameters:
    ///   - points: The mark's corners.
    ///   - projection: The direction and depth of the projection.
    ///   - maximumPoints: The most points to return.
    ///   - maximumFragments: The most fragments to return.
    /// - Returns: The clipped points and the fragments that use them.
    func markFragments(
        points: [Vector3], projection: Vector3, maximumPoints: Int32, maximumFragments: Int32
    ) -> (points: [Vector3], fragments: [MarkFragment]) {
        client.renderer.markFragments(
            points: points, projection: projection, maximumPoints: maximumPoints, maximumFragments: maximumFragments)
    }

    /// Returns the loaded collision map.
    ///
    /// - Returns: The map.
    /// - Throws: `EngineError.drop(_:)` when none is loaded, with id's message for a bad handle.
    private func loadedMap() throws(EngineError) -> CollisionMap {
        guard let map = client.world.map else { throw .drop("CM_ClipHandleToModel: bad handle 0") }
        return map
    }
}
