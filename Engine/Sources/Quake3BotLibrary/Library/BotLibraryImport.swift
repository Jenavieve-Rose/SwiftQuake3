// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/botlib.h (`botlib_import_t`), server/sv_bot.c (the server's answers)

public import Quake3Foundation

/// A type that answers the bot library's questions about the world (`botlib_import_t`, `botlib.h`).
///
/// id's library reached the engine only through a table of functions that the server filled in
/// (`SV_BotInitBotLib`, `sv_bot.c`). The port keeps that boundary: the bot library never imports the server or the
/// collision code, and every question it asks of the world goes through a value of this type that the caller
/// passes in for the duration of one call. The server answers with its world (`sv_bot.c`'s `BotImport_*`); tests
/// answer with the collision code on a loaded map.
///
/// Files, memory and the debug drawing of id's table are not here: the library reads files through the
/// `GameFileSystem` it is given at setup, owns its memory, and draws nothing.
///
/// ```swift
/// let place = library.pointAreaNumber(origin)
/// let result = try library.startFrame(time: 0.1, world: serverWorld)
/// ```
public protocol BotLibraryImport {
    /// Writes a message of the library to the console (`Print`).
    ///
    /// - Parameters:
    ///   - kind: How serious the message is, which chooses its prefix.
    ///   - text: The message, game text with one scalar per byte.
    func print(_ kind: BotPrintKind, _ text: String)

    /// Returns where a box moving through the world and its entities stops (`Trace`, `SV_Trace`).
    ///
    /// - Parameters:
    ///   - start: Where the box's origin starts.
    ///   - mins: The box's lower corner, relative to its origin.
    ///   - maxs: The box's upper corner, relative to its origin.
    ///   - end: Where the box's origin would end if nothing is in the way.
    ///   - passEntity: The entity the trace ignores, or `ENTITYNUM_NONE` (1023).
    ///   - contentMask: The contents that stop the box (`CONTENTS_*`).
    /// - Returns: The trace.
    func trace(
        from start: Vector3, mins: Vector3, maxs: Vector3, to end: Vector3, passEntity: Int32, contentMask: Int32
    ) -> BotTrace

    /// Returns where a box moving against one entity alone stops (`EntityTrace`, `SV_ClipToEntity`).
    ///
    /// - Parameters:
    ///   - start: Where the box's origin starts.
    ///   - mins: The box's lower corner, relative to its origin.
    ///   - maxs: The box's upper corner, relative to its origin.
    ///   - end: Where the box's origin would end if nothing is in the way.
    ///   - entity: The entity's number.
    ///   - contentMask: The contents that stop the box (`CONTENTS_*`).
    /// - Returns: The trace.
    func entityTrace(
        from start: Vector3, mins: Vector3, maxs: Vector3, to end: Vector3, entity: Int32, contentMask: Int32
    ) -> BotTrace

    /// Returns the contents of the world and its entities at a point (`PointContents`, `SV_PointContents`).
    ///
    /// - Parameter point: The point.
    /// - Returns: The `CONTENTS_*` bits of everything there.
    func pointContents(at point: Vector3) -> Int32

    /// Returns `true` if one point is in the other's potentially visible set and no closed door is between
    /// them (`inPVS`, `SV_inPVS`); otherwise, `false`.
    ///
    /// - Parameters:
    ///   - first: One point.
    ///   - second: The other point.
    /// - Returns: Whether the points may see each other.
    func isInPotentiallyVisibleSet(_ first: Vector3, _ second: Vector3) -> Bool

    /// The text of the loaded map's entity lump (`BSPEntityData`, `CM_EntityString`), one scalar per byte.
    var entityText: String { get }

    /// Returns the bounds of one of the map's brush models, grown to a cube when it is turned
    /// (`BSPModelMinsMaxsOrigin`).
    ///
    /// - Parameters:
    ///   - model: The model's number, 0 for the world.
    ///   - angles: The model's angles in degrees; any that is not zero makes the bounds a cube of its radius.
    /// - Returns: The lower and upper corners, and the origin, which id's server always gives as zero.
    func modelBounds(model: Int32, angles: Vector3) -> (mins: Vector3, maxs: Vector3, origin: Vector3)

    /// Runs a command for a bot as if its client had sent it (`BotClientCommand`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - command: The command, game text with one scalar per byte.
    func clientCommand(client: Int32, _ command: String)
}

/// How serious a message of the bot library is (`PRT_*`, `botlib.h`).
///
/// The server puts a prefix before the text for each kind (`BotImport_Print`, `sv_bot.c`): none for a message,
/// a yellow `Warning: ` and red `Error: ` and `Fatal: `; an exit stops the game with a red `Exit: `.
public enum BotPrintKind: Int32, Sendable, CaseIterable {
    /// An ordinary message (`PRT_MESSAGE`).
    case message = 1

    /// A warning (`PRT_WARNING`).
    case warning = 2

    /// An error the library survives (`PRT_ERROR`).
    case error = 3

    /// An error the library does not survive (`PRT_FATAL`).
    case fatal = 4

    /// An error that stops the game (`PRT_EXIT`).
    case exit = 5
}

/// The result of a trace for the bot library (`bsp_trace_t`, `botlib.h`).
///
/// The server fills it from a collision trace (`BotImport_Trace`, `sv_bot.c`): the expansion distance, side number
/// and contents that `bsp_trace_t` also has are always zero there, so the port leaves them out.
///
/// ```swift
/// let result = world.trace(from: start, mins: mins, maxs: maxs, to: end, passEntity: entity, contentMask: mask)
/// if result.fraction < 1 { stop(at: result.endPosition) }
/// ```
public struct BotTrace: Sendable, Equatable {
    /// A Boolean value that indicates whether the whole move was inside a solid.
    public var allSolid: Bool

    /// A Boolean value that indicates whether the move started inside a solid.
    public var startSolid: Bool

    /// How far the box got, from 0 at the start to 1 at the end.
    public var fraction: Float

    /// Where the box's origin stopped.
    public var endPosition: Vector3

    /// The plane the box hit, when it hit one.
    public var plane: Plane

    /// The surface flags (`SURF_*`) of what the box hit (`surface.value`).
    public var surfaceFlags: Int32

    /// The number of the entity the box hit: `ENTITYNUM_WORLD` (1022) for the world, `ENTITYNUM_NONE` (1023) for
    /// nothing.
    public var entity: Int32

    /// Creates a trace from its parts.
    ///
    /// - Parameters:
    ///   - allSolid: Whether the whole move was inside a solid.
    ///   - startSolid: Whether the move started inside a solid.
    ///   - fraction: How far the box got, from 0 to 1.
    ///   - endPosition: Where the box's origin stopped.
    ///   - plane: The plane the box hit.
    ///   - surfaceFlags: The surface flags of what it hit.
    ///   - entity: The number of the entity it hit.
    public init(
        allSolid: Bool, startSolid: Bool, fraction: Float, endPosition: Vector3, plane: Plane, surfaceFlags: Int32,
        entity: Int32
    ) {
        self.allSolid = allSolid
        self.startSolid = startSolid
        self.fraction = fraction
        self.endPosition = endPosition
        self.plane = plane
        self.surfaceFlags = surfaceFlags
        self.entity = entity
    }
}
