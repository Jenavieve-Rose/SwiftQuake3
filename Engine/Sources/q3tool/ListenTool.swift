// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Audio
import Quake3Client
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation

/// The subcommand `listen`, which plays a recorded demo's sound through PHASE in real time, for a person to hear.
///
/// The client plays the demo as the game would, with the cgame's bytecode and a renderer that only records, and
/// its sound system is a ``DirectedSoundSystem`` playing through ``PHASEAudioOutput`` on the Mac's output. The
/// client runs a frame about every 16 milliseconds of the wall clock, the sound system's clock, until the demo
/// ends or the time asked for has passed. Options before the demo's name set the sound's console variables, such
/// as `s_spatialMode classic`.
///
/// ```
/// q3tool listen --data ../Game3 four
/// q3tool listen --data ../Game3 --seconds 30 --set s_spatialMode classic four
/// ```
struct ListenTool {
    /// How to use the subcommand.
    static let usage = """
        usage: q3tool listen --data <folder> [--seconds <n>] [--set <variable> <value>]... <demo>
        Plays a demo in baseq3/demos (four, or four.dm_68) with its sound through PHASE, in real time.
        """

    /// The game's data folder, which holds `baseq3`.
    private let dataFolder: URL

    /// The demo's name, as the console's `demo` command takes it.
    private let demo: String

    /// The longest the demo plays, in seconds, or `nil` to play it to its end.
    private let seconds: Double?

    /// The console variables to set before the demo starts, in order.
    private let settings: [(name: String, value: String)]

    /// Creates the subcommand from its arguments.
    ///
    /// - Parameter arguments: The words after `listen`.
    /// - Throws: ``ToolError`` with the usage when an option has no value or the folder or demo is missing.
    init(arguments: [String]) throws {
        var rest = arguments[...]
        var folder: String?
        var seconds: Double?
        var settings: [(String, String)] = []
        while let word = rest.first, word.hasPrefix("--") {
            rest.removeFirst()
            switch word {
            case "--data": folder = rest.popFirst()
            case "--seconds": seconds = rest.popFirst().flatMap(Double.init)
            case "--set":
                guard let name = rest.popFirst(), let value = rest.popFirst() else { throw ToolError(Self.usage) }
                settings.append((name, value))
            default: throw ToolError(Self.usage)
            }
        }
        guard let folder, let demo = rest.first, rest.count == 1 else { throw ToolError(Self.usage) }
        dataFolder = URL(filePath: folder)
        self.demo = demo
        self.seconds = seconds
        self.settings = settings
    }

    /// The variables the host registers before the client starts (`Com_Init`, `common.c`).
    private static let hostVariables: [(String, String, ConsoleVariableFlags)] = [
        ("dedicated", "0", .latched), ("com_maxfps", "85", .archive), ("timescale", "1", [.cheat, .systemInfo]),
        ("fixedtime", "0", .cheat), ("com_speeds", "0", []), ("timedemo", "0", .cheat),
        ("com_cameraMode", "0", .cheat), ("sv_running", "0", .readOnly), ("cl_running", "0", .readOnly),
        ("vm_cgame", "1", .archive), ("vm_ui", "1", .archive), ("developer", "0", .temporary),
        ("cl_paused", "0", .readOnly), ("sv_paused", "0", .readOnly),
    ]

    /// Plays the demo, printing the console's text as it comes and the sound system's `s_info` at the end, and shuts
    /// the sound down.
    ///
    /// - Throws: `EngineError` when the client stops, or ``ToolError`` when the demo never starts.
    func run() throws {
        // Nothing is saved, so the second folder never comes to be.
        let unused = FileManager.default.temporaryDirectory.appending(path: "q3tool-\(UUID().uuidString)")
        let files = try GameFileSystem(folders: GameFolders(data: dataFolder, saved: unused))
        let started = ContinuousClock.now
        let milliseconds: () -> Int32 = {
            let elapsed = ContinuousClock.now - started
            return Int32(elapsed.components.seconds * 1_000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
        }
        let sound = DirectedSoundSystem(
            read: { path throws(MalformedDataError) in try files.contents(of: path) }, milliseconds: milliseconds,
            makeOutput: { mode throws(EngineError) in try PHASEAudioOutput(mode: mode) })
        let client = try makeClient(files: files, sound: sound)
        defer { sound.shutdown() }
        try play(client, milliseconds: milliseconds)
        var shell = client
        try shell.executeNow("s_info")
        print(client.takeOutput(), terminator: "")
    }

    /// Returns a started client whose sound plays through `sound`, with the settings asked for.
    ///
    /// - Parameters:
    ///   - files: The game's files.
    ///   - sound: The sound system, attached here before the client starts.
    /// - Returns: The client, with the demo's command queued.
    /// - Throws: `EngineError` when a variable can't be set or the client can't start.
    private func makeClient(files: GameFileSystem, sound: DirectedSoundSystem) throws -> GameClient {
        var variables = ConsoleVariables()
        for (name, value, flags) in Self.hostVariables {
            try variables.register(name, defaultValue: value, flags: flags)
        }
        let client = GameClient(
            files: files, renderer: RecordingRenderer(files: files, recording: CallRecording()), sound: sound,
            variables: variables)
        // The client is a class: a variable holding it lets the console's mutating methods run on it.
        var shell = client
        shell.registerVariableCommands()
        shell.registerCommands()
        shell.registerKeyCommands()
        shell.registerFileCommands()
        try sound.attach(to: client)
        for (name, value) in settings { try client.variables.set(name, to: value) }
        try client.start()
        shell.addCommandText("demo \(demo)\n")
        return client
    }

    /// Runs the client's frames on the wall clock until the demo ends or the time is up.
    ///
    /// - Parameters:
    ///   - client: The started client.
    ///   - milliseconds: The wall clock since the tool started, in milliseconds.
    /// - Throws: `EngineError` when the client stops, or ``ToolError`` when the demo never starts.
    private func play(_ client: GameClient, milliseconds: () -> Int32) throws {
        var shell = client
        var hasStarted = false
        var last = milliseconds()
        let limit = seconds.map { Int32($0 * 1_000) + last }
        while limit.map({ milliseconds() < $0 }) ?? true {
            Thread.sleep(forTimeInterval: 0.016)
            let now = milliseconds()
            try shell.executeCommandBuffer()
            try client.runFrame(milliseconds: max(now - last, 1))
            last = now
            print(client.takeOutput(), terminator: "")
            if client.connection.isPlayingDemo {
                hasStarted = true
            } else if hasStarted {
                return
            } else if now > 10_000 {
                throw ToolError("the demo \(demo) never started")
            }
        }
    }
}
