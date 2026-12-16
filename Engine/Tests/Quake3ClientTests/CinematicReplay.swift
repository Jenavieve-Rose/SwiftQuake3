// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Synchronization
import Testing

@testable import Quake3Client

/// Plays the steps of `assets-roq.txt` through the port's client, writing the rows id's film capture writes
/// (`RunRoQStep`, `Reference/id/assets_roq.c`).
///
/// The client draws into a ``RecordingRenderer`` and plays into a ``RecordingSoundSystem``; their calls become the
/// capture's rows as its stand-ins write them. The film clock moves on by a step each time the client reads it, as
/// the capture's `CL_ScaledMilliseconds` does, so that both read the same times in the same order.
///
/// ```swift
/// let replay = try CinematicReplay(trace)
/// for step in trace.steps { #expect(try replay.run(step) == CinematicReplay.comparable(step)) }
/// ```
final class CinematicReplay {
    /// The client under test.
    let client: GameClient

    /// The folder the trace's films are in.
    private let workspace: TemporaryWorkspace

    /// Where the renderer and the sound system write their calls.
    private let recording = CallRecording()

    /// The film clock the client reads.
    private let clock = FilmClock()

    /// Creates a replay whose films are those of a trace's `loose` steps.
    ///
    /// - Parameter trace: The trace.
    /// - Throws: The file system's error when a file can't be made; `EngineError` when a variable can't be made.
    convenience init(_ trace: ReferenceTrace) throws {
        let workspace = try TemporaryWorkspace()
        for step in trace.steps where step.verb == "loose" {
            try workspace.write(Data(step.field(1).gameBytes.dropFirst()), to: step.field(0))
        }
        try self.init(
            workspace: workspace,
            folders: GameFolders(
                data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home")))
    }

    /// Creates a replay whose films are those of id's nine archives.
    ///
    /// - Throws: `CocoaError` without retail data; the file system's error when the archives can't be read.
    convenience init() throws {
        let workspace = try TemporaryWorkspace()
        try self.init(workspace: workspace, folders: try workspace.linkRetailArchives())
    }

    /// Creates a replay that reads its films from a game's folders.
    ///
    /// The variables are those the capture makes when it first plays (`Prepare`, `assets_roq.c`), and the screen is
    /// 640 × 480.
    ///
    /// - Parameters:
    ///   - workspace: The folder that holds the game's folders, kept until the replay ends.
    ///   - folders: The game's folders.
    /// - Throws: The file system's error when the folders can't be read; `EngineError` when a variable can't be
    ///   made.
    private init(workspace: TemporaryWorkspace, folders: GameFolders) throws {
        self.workspace = workspace
        let files = try GameFileSystem(folders: folders)
        var variables = ConsoleVariables()
        try variables.register("r_inGameVideo", defaultValue: "1", flags: .archive)
        try variables.register("timescale", defaultValue: "1", flags: [.cheat, .systemInfo])
        try variables.register("nextmap", defaultValue: "", flags: .temporary)
        let clock = clock
        client = GameClient(
            files: files, renderer: RecordingRenderer(files: files, recording: recording),
            sound: RecordingSoundSystem(files: files, recording: recording), variables: variables,
            environment: ClientEnvironment(milliseconds: { clock.read() }))
        client.configuration.width = 640
        client.configuration.height = 480
        client.shell.registerCommands()
        client.shell.addCommand("cinematic") { arguments, client throws(EngineError) in
            try client.playCinematicCommand(arguments)
        }
    }

    /// Returns a step's expected rows without what id printed, which the port's client prints only for developers.
    ///
    /// - Parameter step: A step of the trace.
    /// - Returns: The rows that ``run(_:)`` must give.
    static func comparable(_ step: ReferenceTrace.Step) -> [[String]] {
        step.rows.filter { $0.first != "print" }
    }

    /// Runs one step and returns its rows.
    ///
    /// - Parameter step: A step of the trace.
    /// - Returns: The rows, as the capture writes them.
    /// - Throws: `EngineError` when the client fails.
    func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        var rows: [[String]] = []
        switch step.verb {
        case "loose", "mount": return []
        case "force":
            if !step.field(0).hasPrefix("fs_") { try client.setVariable(step.field(0), to: step.field(1)) }
            return []
        case "film": return try decode(step)
        case "filmclock":
            clock.set(time: Int32(step.number(0)), step: Int32(step.number(1)))
            return []
        case "video":
            client.configuration.width = Int32(step.number(0))
            client.configuration.height = Int32(step.number(1))
            return []
        case "now": try client.shell.executeNow(step.field(0))
        case "run": try client.shell.executeCommandBuffer()
        case "cinplay":
            let area = SIMD4((1...4).map { Int32(step.number($0)) })
            let handle = try client.playCinematic(
                step.field(0), area: area, flags: CinematicFlags(rawValue: Int32(step.number(5))))
            rows = takeCalls() + [["handle", "\(handle)"]]
        case "cinrun": rows = try status(of: client.runCinematic(Int32(step.number(0))))
        case "cinstop": rows = try status(of: client.stopCinematic(Int32(step.number(0))))
        case "cinextents":
            client.setCinematicExtents(
                Int32(step.number(0)), area: SIMD4((1...4).map { Int32(step.number($0)) }))
        case "cindraw": client.drawCinematic(Int32(step.number(0)))
        case "cinupload": client.uploadCinematic(Int32(step.number(0)))
        case "screenrun": try client.runScreenCinematic()
        case "screendraw": client.drawScreenCinematic()
        case "screenstop": try client.stopScreenCinematic()
        case "closeall": try client.closeAllCinematics()
        case "cinema": break
        default: Issue.record("Unknown step \(step)")
        }
        if rows.isEmpty { rows = takeCalls() }
        return step.verb == "now" || step.verb == "run" ? rows : rows + cinemaRows()
    }

    /// Returns the calls made so far and a row of what a run or stop returned.
    ///
    /// - Parameter status: The status.
    /// - Returns: The rows.
    private func status(of status: RoQStatus) -> [[String]] {
        takeCalls() + [["status", "\(status.rawValue)"]]
    }

    /// Plays a film and reads its chunks without a clock, as the capture's step `film` does (`DecodeFilm`).
    ///
    /// - Parameter step: The step: the film's name, its flags, and how many chunks at most.
    /// - Returns: The rows.
    /// - Throws: `EngineError` when the film can't take a slot.
    private func decode(_ step: ReferenceTrace.Step) throws -> [[String]] {
        let limit = step.fields.count > 2 ? step.number(2) : -1
        let handle = try client.playCinematic(
            step.field(0), area: SIMD4(0, 0, 640, 480), flags: CinematicFlags(rawValue: Int32(step.number(1))))
        var rows = takeCalls()
        guard handle >= 0 else { return rows + [["film", "\(handle)"]] }
        let index = Int(handle)
        client.cinematics.slots[index].film.isDirty = false
        var chunks = 0
        while chunks != limit, client.cinematics.slots[index].film.status == .play {
            client.cinematics.current = index
            client.interruptCinematic()
            rows += takeCalls()
            if client.cinematics.slots[index].film.status == .looped {
                rows.append(["looped", ""])
                client.cinematics.slots[index].film.status = .play
            }
            let film = client.cinematics.slots[index].film
            if film.isDirty {
                let pixels = film.frame(
                    in: client.cinematics.workspace, width: film.frameWidth, height: film.frameHeight)
                rows.append(["frame", "\(film.frameCount)\t\(film.frameWidth)\t\(film.frameHeight)\t" + crc(pixels)])
                client.cinematics.slots[index].film.isDirty = false
            }
            chunks += 1
        }
        let film = client.cinematics.slots[index].film
        rows.append(["film", "\(handle)\t\(film.status.rawValue)\t\(film.frameCount)\t\(film.played)"])
        client.cinematics.current = index
        try client.shutdownCinematic()
        client.cinematics.slots[index].film.close()
        client.cinematics.slots[index].name = ""
        client.cinematics.current = -1
        return rows + takeCalls()
    }

    /// Returns the renderer's and sound system's calls since the last time, as the capture's stand-ins write them.
    ///
    /// - Returns: The rows: `sound` for raw samples, `restart` for the mixer's update before a film's stereo
    ///   sound, `stopall`, and the renderer's `drawstretchraw` and `uploadcinematic` as they are.
    private func takeCalls() -> [[String]] {
        recording.takeLines().compactMap { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            switch (fields[0], fields.count > 1 ? fields[1] : "") {
            case ("sound", "rawsamples"): return ["sound", fields[2...6].joined(separator: "\t")]
            case ("sound", "update"): return ["restart", ""]
            case ("sound", "stopall"): return ["stopall", ""]
            case ("drawstretchraw", _), ("uploadcinematic", _):
                return [fields[0], fields.dropFirst().joined(separator: "\t")]
            default:
                Issue.record("Unexpected call \(line)")
                return nil
            }
        }
    }

    /// Returns the rows of the films' state: the connection state and handles, then each slot with a file name
    /// (`WriteCinema`).
    ///
    /// - Returns: The rows.
    private func cinemaRows() -> [[String]] {
        let table = client.cinematics
        var rows = [
            [
                "cinema",
                "\(client.state.rawValue)\t\(table.screen)\t\(table.current)\t\(table.workspace.currentHandle)",
            ]
        ]
        for (handle, slot) in table.slots.enumerated() where !slot.name.isEmpty {
            let film = slot.film
            let fields: [String] = [
                "\(handle)", slot.name, "\(film.status.rawValue)", "\(film.frameCount)", flag(film.isDirty),
                flag(film.isLooping), flag(film.holdsAtEnd), "\(slot.wallState)", "\(slot.area.x)", "\(slot.area.y)",
                "\(slot.area.z)", "\(slot.area.w)", "\(slot.startTime)", "\(slot.lastTime)",
                "\(film.frameOffset ?? -1)", "\(slot.framesDue)",
            ]
            rows.append(["slot", fields.joined(separator: "\t")])
        }
        return rows
    }

    /// Returns a Boolean as C's `qboolean` prints.
    ///
    /// - Parameter value: The value.
    /// - Returns: `"1"` or `"0"`.
    private func flag(_ value: Bool) -> String { value ? "1" : "0" }

    /// Returns the CRC-32 of pixels as eight hexadecimal digits.
    ///
    /// - Parameter pixels: The bytes, or `nil` for none.
    /// - Returns: The checksum.
    private func crc(_ pixels: [UInt8]?) -> String {
        var checksum = CRC32()
        checksum.update(with: pixels ?? [])
        return checksum.value.eightHexadecimalDigits
    }
}

/// A clock that moves on by a fixed step each time it is read, as the film capture's `CL_ScaledMilliseconds` does
/// (`Reference/id/assets_roq.c`).
///
/// The client reads it through its environment's `milliseconds` closure, which must be `Sendable`, so the time is
/// kept behind a lock.
///
/// ```swift
/// let clock = FilmClock()
/// clock.set(time: 1000, step: 7)
/// clock.read()  // 1000, then 1007
/// ```
final class FilmClock: Sendable {
    /// The time the next read gives, and how far each read moves it, in milliseconds.
    private let state = Mutex<(time: Int32, step: Int32)>((0, 0))

    /// Sets the time the next read gives and how far each read moves it.
    ///
    /// - Parameters:
    ///   - time: The time the next read gives, in milliseconds.
    ///   - step: How far each read moves the clock, in milliseconds; 0 stops it.
    func set(time: Int32, step: Int32) {
        state.withLock { $0 = (time, step) }
    }

    /// Returns the clock's time and moves it on by its step.
    ///
    /// - Returns: The time, in milliseconds.
    func read() -> Int32 {
        state.withLock { state in
            defer { state.time &+= state.step }
            return state.time
        }
    }
}
