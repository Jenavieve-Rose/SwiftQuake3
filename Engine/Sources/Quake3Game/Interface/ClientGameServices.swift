// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Collision
public import Quake3Commands
public import Quake3FileSystem
public import Quake3Foundation
public import Quake3Networking

/// A type that answers the native `cgame` module's calls to the client: the `trap_*` functions of
/// `cg_syscalls.c` that baseq3's module uses.
///
/// Each method does what the client does for the matching `ClientGameImport` call of the bytecode, with Swift
/// values in place of the module's memory, so both modules see the same answers and leave the same calls on the
/// renderer and the sound system. Calls that only *Team Arena*'s module makes are added with Phase 17.
///
/// The sounds and the renderer's calls are in ``ClientGameSceneServices``, which this protocol refines.
///
/// ```swift
/// let shader = services.registerShader("gfx/2d/bigchars", hasMipmaps: true)
/// services.drawStretchPicture(x: 0, y: 0, width: 16, height: 16, textureCoordinates: [0, 0, 1, 1], shader: shader)
/// ```
public protocol ClientGameServices: ClientGameSceneServices {
    // MARK: Console

    /// Prints text on the console (`trap_Print`).
    ///
    /// - Parameter text: The text.
    func print(_ text: String)

    /// Returns the milliseconds since the program started (`trap_Milliseconds`).
    ///
    /// - Returns: The time in milliseconds.
    func milliseconds() -> Int32

    /// Registers a console variable and returns the module's copy of it (`trap_Cvar_Register`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - defaultValue: The value it takes when it has none yet.
    ///   - flags: Its flags, joined with any it has.
    /// - Returns: The copy, up to date.
    /// - Throws: `EngineError` when the name or value is not allowed.
    func registerVariable(
        named name: String, defaultValue: String, flags: ConsoleVariableFlags
    ) throws(EngineError) -> GameVariable

    /// Brings the module's copy of a console variable up to date (`trap_Cvar_Update`).
    ///
    /// - Parameter variable: The copy.
    /// - Throws: `EngineError.drop(_:)` when the handle is not a variable or the value is too long.
    func update(_ variable: inout GameVariable) throws(EngineError)

    /// Sets a console variable (`trap_Cvar_Set`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - value: The new value.
    /// - Throws: `EngineError` when the name or value is not allowed.
    func setVariable(_ name: String, to value: String) throws(EngineError)

    /// Returns a console variable's value, or the empty string (`trap_Cvar_VariableStringBuffer`).
    ///
    /// The caller cuts it to its buffer's size, as the bytecode's buffer does.
    ///
    /// - Parameter name: The variable's name.
    /// - Returns: The value.
    func variableText(_ name: String) -> String

    /// The number of arguments of the command being run, its name included (`trap_Argc`).
    var argumentCount: Int { get }

    /// Returns an argument of the command being run, or the empty string past the last (`trap_Argv`).
    ///
    /// - Parameter index: The argument's number; 0 is the command's name.
    /// - Returns: The argument.
    func argument(_ index: Int) -> String

    /// Returns the arguments of the command being run after its name, joined by spaces (`trap_Args`).
    ///
    /// - Returns: The arguments.
    func argumentsText() -> String

    /// Adds text to the end of the console's command buffer (`trap_SendConsoleCommand`).
    ///
    /// - Parameter text: The commands, each ending with a new line or semicolon.
    func addConsoleText(_ text: String)

    /// Makes a console command known, so that the console passes it to the module (`trap_AddCommand`).
    ///
    /// - Parameter name: The command's name.
    func addCommand(_ name: String)

    /// Queues a command for the server (`trap_SendClientCommand`).
    ///
    /// - Parameter text: The command.
    /// - Throws: `EngineError.drop(_:)` when too many commands wait.
    func sendClientCommand(_ text: String) throws(EngineError)

    /// Draws the screen now, calling the module back to draw itself (`trap_UpdateScreen`).
    ///
    /// - Parameter module: The module that is running, which draws its loading screen.
    /// - Throws: `EngineError` when drawing fails.
    func updateScreen<Module: ClientGameModule & ~Copyable>(in module: inout Module) throws(EngineError)

    /// Returns the bytes left for the module, a constant on this engine (`trap_MemoryRemaining`).
    ///
    /// - Returns: The number of bytes.
    func memoryRemaining() -> Int32

    // MARK: Files

    /// Opens a file (`trap_FS_FOpenFile`).
    ///
    /// - Parameters:
    ///   - path: The file's path.
    ///   - mode: What to open it for.
    /// - Returns: The handle and the size in bytes, or `nil` when there is no such file.
    /// - Throws: `EngineError` when no handle is free or the file is damaged.
    func openFile(_ path: String, mode: GameFileMode) throws(EngineError) -> (handle: GameFileHandle, length: Int)?

    /// Returns the length of a file, without opening it (`trap_FS_FOpenFile` with no handle).
    ///
    /// - Parameter path: The file's path in the game's folders.
    /// - Returns: The length in bytes, or a number below 1 when the file is missing.
    func fileLength(_ path: String) -> Int

    /// Reads bytes from a file (`trap_FS_Read`).
    ///
    /// - Parameters:
    ///   - count: The most bytes to read.
    ///   - handle: The file.
    /// - Returns: The bytes read.
    /// - Throws: `EngineError` when the file is damaged.
    func readFile(_ count: Int, from handle: GameFileHandle) throws(EngineError) -> [UInt8]

    /// Closes a file (`trap_FS_FCloseFile`).
    ///
    /// - Parameter handle: The file.
    func closeFile(_ handle: GameFileHandle)

    // MARK: Collision

    /// Loads the map's collision model (`trap_CM_LoadMap`).
    ///
    /// - Parameter path: The map's path, such as `maps/q3dm17.bsp`.
    /// - Throws: `EngineError` when the map can't be read.
    func loadMap(_ path: String) throws(EngineError)

    /// Returns how many models the map has, the world included (`trap_CM_NumInlineModels`).
    ///
    /// - Returns: The number of models.
    func inlineModelCount() -> Int32

    /// Returns the clip handle of one of the map's models (`trap_CM_InlineModel`).
    ///
    /// - Parameter index: The model's number; 0 is the world.
    /// - Returns: The handle.
    /// - Throws: `EngineError.drop(_:)` when the map has no such model.
    func inlineModel(_ index: Int32) throws(EngineError) -> Int32

    /// Returns the clip handle of a box that stands in for an entity (`trap_CM_TempBoxModel`).
    ///
    /// - Parameter bounds: The box.
    /// - Returns: The handle.
    func temporaryBox(_ bounds: Bounds) -> Int32

    /// Returns the contents of a model at a point (`trap_CM_PointContents`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - model: The model's clip handle; 0 is the world.
    /// - Returns: The contents.
    /// - Throws: `EngineError.drop(_:)` when no map is loaded or the handle is bad.
    func pointContents(_ point: Vector3, model: Int32) throws(EngineError) -> ContentFlags

    /// Returns the contents of a model moved to a place, at a point (`trap_CM_TransformedPointContents`).
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - model: The model's clip handle.
    ///   - origin: Where the model is.
    ///   - angles: How the model is turned, in degrees.
    /// - Returns: The contents.
    /// - Throws: `EngineError.drop(_:)` when no map is loaded or the handle is bad.
    func transformedPointContents(
        _ point: Vector3, model: Int32, origin: Vector3, angles: Vector3
    ) throws(EngineError) -> ContentFlags

    /// Returns how far a box moves through a model before it hits something (`trap_CM_BoxTrace` and
    /// `trap_CM_TransformedBoxTrace`).
    ///
    /// - Parameters:
    ///   - start: The box's starting point.
    ///   - end: The box's ending point.
    ///   - box: The box, around the point.
    ///   - model: The model's clip handle; 0 is the world.
    ///   - mask: The contents that stop the box.
    ///   - placement: Where the model is moved to and how it is turned, or `nil` for where it is.
    /// - Returns: The trace.
    /// - Throws: `EngineError.drop(_:)` when no map is loaded or the handle is bad.
    func trace(
        from start: Vector3, to end: Vector3, box: Bounds, model: Int32, mask: ContentFlags,
        placement: ModelPlacement?
    ) throws(EngineError) -> TraceResult

    /// Returns the pieces of the world's surfaces inside a polygon pushed along a direction, for a mark
    /// (`trap_CM_MarkFragments`).
    ///
    /// - Parameters:
    ///   - points: The polygon's corners.
    ///   - projection: The direction and depth of the push.
    ///   - maximumPoints: The most corners to return.
    ///   - maximumFragments: The most pieces to return.
    /// - Returns: The corners of all the pieces, and each piece's first corner and number of corners.
    func markFragments(
        points: [Vector3], projection: Vector3, maximumPoints: Int32, maximumFragments: Int32
    ) -> (points: [Vector3], fragments: [MarkFragment])

    // MARK: State

    /// Returns the size of the window (`trap_GetGlconfig`).
    ///
    /// - Returns: The size in pixels.
    func screenSize() -> ScreenSize

    /// Returns the configuration strings of the game state (`trap_GetGameState`).
    ///
    /// - Returns: All 1,024 strings, empty where the server set none.
    func configurationStrings() -> [String]

    /// Returns the number and time of the last snapshot the client read (`trap_GetCurrentSnapshotNumber`).
    ///
    /// - Returns: The snapshot's number and the server's time in it.
    func currentSnapshotNumber() -> (number: Int32, serverTime: Int32)

    /// Returns a snapshot the client still holds, or `nil` (`trap_GetSnapshot`).
    ///
    /// - Parameter number: The snapshot's number.
    /// - Returns: The snapshot; `nil` when it was dropped or is too old.
    /// - Throws: `EngineError.drop(_:)` when the number is later than the client's last.
    func snapshot(_ number: Int32) throws(EngineError) -> ClientGameSnapshot?

    /// Makes a server command the current command, whose words ``argument(_:)`` then gives
    /// (`trap_GetServerCommand`).
    ///
    /// - Parameter number: The command's number.
    /// - Returns: `true` if the module should run it; `false` when the client handled it.
    /// - Throws: `EngineError` when the command is gone, or disconnects.
    func serverCommand(_ number: Int32) throws(EngineError) -> Bool

    /// Returns the number of the latest user command (`trap_GetCurrentCmdNumber`).
    ///
    /// - Returns: The number.
    func currentCommandNumber() -> Int32

    /// Returns a user command the client still holds, or `nil` (`trap_GetUserCmd`).
    ///
    /// - Parameter number: The command's number.
    /// - Returns: The command; `nil` when it is too old.
    /// - Throws: `EngineError.drop(_:)` when the number is later than the latest.
    func userCommand(_ number: Int32) throws(EngineError) -> UserCommand?

    /// Sets the weapon and the mouse's scale that the client puts in its user commands (`trap_SetUserCmdValue`).
    ///
    /// - Parameters:
    ///   - weapon: The weapon chosen.
    ///   - sensitivity: The scale of the mouse, smaller when zoomed.
    func setUserCommandValue(weapon: Int32, sensitivity: Float)

    /// The input the module receives besides the game: the `KEYCATCH_*` bits (`trap_Key_GetCatcher` and
    /// `trap_Key_SetCatcher`).
    var keyCatchers: Int32 { get set }
}
