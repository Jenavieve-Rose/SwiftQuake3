// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/cl_cin.c` (`CL_PlayCinematic_f`,
// `SCR_DrawCinematic`, `SCR_RunCinematic`, `SCR_StopCinematic`), `code/client/cl_ui.c` and `cl_cgame.c` (their
// `CIN_` system calls) and `code/qcommon/common.c` (the intro in `Com_Init`).
import Quake3Assets
import Quake3Commands
import Quake3Foundation
import Quake3VM

extension GameClient {
    /// The number of runs in a row whose clock stays still after which the `cinematic` command stops waiting for
    /// the film's first frame.
    ///
    /// id waits for as long as it takes, which on a clock that doesn't move is for ever.
    static let stillClockRuns = 100_000

    /// The `cinematic` command: plays a film full screen, and waits for its first frame (`CL_PlayCinematic_f`).
    ///
    /// The second word `1` holds the last frame at the end, as `demoend.roq` and `end.roq` always do; `2` loops.
    ///
    /// ```swift
    /// try client.playCinematicCommand(CommandArguments(tokenizing: "cinematic idlogo.RoQ"))
    /// ```
    ///
    /// - Parameter arguments: The command's words.
    /// - Throws: `EngineError` when the film can't take a slot, or the menus fail.
    func playCinematicCommand(_ arguments: CommandArguments) throws(EngineError) {
        printDeveloper("CL_PlayCinematic_f\n")
        if state == .cinematic { try stopScreenCinematic() }
        let name = arguments[1]
        let option = arguments[2].gameBytes.first
        var flags = CinematicFlags.system
        if option == UInt8(ascii: "1") || name.matchesIgnoringCase("demoend.roq") || name.matchesIgnoringCase("end.roq")
        {
            flags.insert(.hold)
        }
        if option == UInt8(ascii: "2") { flags.insert(.loop) }
        sound.stopAllSounds()
        cinematics.screen = Int(try playCinematic(name, area: SIMD4(0, 0, 640, 480), flags: flags))
        guard cinematics.screen >= 0 else { return }
        // Wait for the first frame: the codebook and the sound come before it.
        var stillRuns = 0
        repeat {
            let index = cinematics.current
            let before = index >= 0 ? cinematics.slots[index].lastTime : 0
            try runScreenCinematic()
            guard index >= 0, cinematics.current >= 0 else { break }
            stillRuns = cinematics.slots[index].lastTime == before ? stillRuns + 1 : 0
        } while cinematics.slots[cinematics.current].film.frameOffset == nil
            && cinematics.slots[cinematics.current].film.status == .play && stillRuns < Self.stillClockRuns
    }

    /// Draws the console's full-screen film (`SCR_DrawCinematic`).
    func drawScreenCinematic() {
        if CinematicTable.isValid(Int32(cinematics.screen)) { drawCinematic(Int32(cinematics.screen)) }
    }

    /// Runs the console's full-screen film, once a frame after the sound (`SCR_RunCinematic`).
    ///
    /// - Throws: `EngineError` when the film's end can't clear the variable `nextmap`.
    func runScreenCinematic() throws(EngineError) {
        if CinematicTable.isValid(Int32(cinematics.screen)) { try runCinematic(Int32(cinematics.screen)) }
    }

    /// Stops the console's full-screen film and every sound (`SCR_StopCinematic`).
    ///
    /// - Throws: `EngineError` when the film's end can't clear the variable `nextmap`.
    func stopScreenCinematic() throws(EngineError) {
        guard CinematicTable.isValid(Int32(cinematics.screen)) else { return }
        try stopCinematic(Int32(cinematics.screen))
        sound.stopAllSounds()
        cinematics.screen = -1
    }

    /// Queues the films that start the game, as `Com_Init` does when the command line has no `+` commands.
    ///
    /// id's logo plays first; the first time the game runs (`com_introplayed` 0), the intro follows it through
    /// `nextmap`, and `com_introplayed` becomes 1. The host calls this once, after the client starts, and only when
    /// it isn't a dedicated server and the command line set nothing going.
    ///
    /// ```swift
    /// if !hasStartupCommands { try client.queueIntroduction() }
    /// ```
    ///
    /// - Throws: `EngineError` when a variable can't be made or set.
    public func queueIntroduction() throws(EngineError) {
        if variables["com_introplayed"] == nil {
            try variables.register("com_introplayed", defaultValue: "0", flags: .archive)
        }
        shell.addCommandText("cinematic idlogo.RoQ\n")
        if variables.integer("com_introplayed") == 0 {
            try setVariable("com_introplayed", to: "1")
            try setVariable("nextmap", to: "cinematic intro.RoQ")
        }
    }

    /// Answers a module's call of films (`CIN_` system calls of `CL_UISystemCalls` and `CL_CgameSystemCalls`).
    ///
    /// The user interface's play prints its name for developers, as `cl_ui.c` does; the cgame's doesn't.
    ///
    /// - Parameters:
    ///   - call: The call: 0 play, 1 stop, 2 run, 3 draw, 4 set extents, counted from the module's play call.
    ///   - isUserInterface: Whether the user interface calls.
    ///   - arguments: Its arguments.
    ///   - memory: The module's memory.
    /// - Returns: The handle for a play, the status for a stop or run, and 0 otherwise.
    /// - Throws: `EngineError` when a film can't take a slot; `VMError.Reason` for an address outside the memory.
    func performCinematicCall(
        _ call: Int, fromUserInterface isUserInterface: Bool, _ arguments: SystemCallArguments,
        in memory: borrowing VMMemory
    ) throws -> Int32 {
        let handle = arguments.integer(0, in: memory)
        switch call {
        case 0:
            if isUserInterface { printDeveloper("UI_CIN_PlayCinematic\n") }
            let area = SIMD4(
                arguments.integer(1, in: memory), arguments.integer(2, in: memory), arguments.integer(3, in: memory),
                arguments.integer(4, in: memory))
            return try playCinematic(
                try arguments.string(0, in: memory), area: area,
                flags: CinematicFlags(rawValue: arguments.integer(5, in: memory)))
        case 1: return try stopCinematic(handle).rawValue
        case 2: return try runCinematic(handle).rawValue
        case 3: drawCinematic(handle)
        default:
            setCinematicExtents(
                handle,
                area: SIMD4(
                    arguments.integer(1, in: memory), arguments.integer(2, in: memory),
                    arguments.integer(3, in: memory), arguments.integer(4, in: memory)))
        }
        return 0
    }
}
