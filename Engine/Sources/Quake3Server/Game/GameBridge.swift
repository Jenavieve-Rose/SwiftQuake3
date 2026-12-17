// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Collision
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// What the server keeps for the game module and how it answers the module's system calls (`SV_GameSystemCalls`,
/// `sv_game.c`).
///
/// ``GameServer`` makes one when it starts and keeps it for its whole life; the game's ``VirtualMachine`` holds it
/// as its handler. It owns what the calls reach: the server's variables, the configstrings, the world of the map,
/// the client slots, and the places in the module's memory where the entities and players are. The machine is not
/// part of it: each call receives the machine, so the bridge can read and write its memory and call it again.
///
/// Calls go first to `SharedSystemCall`, then to ``GameImport``, then to the bot library's ``BotLibraryCall``; the
/// switches over them have no default. The bridge also owns the bot library (``bots``).
///
/// ```swift
/// let bridge = GameBridge(variables: variables, files: files, environment: .stopped)
/// let machine = try VirtualMachine.load(.game, from: files, handler: bridge, print: { bridge.print($0) })
/// ```
final class GameBridge: SystemCallHandler {
    /// The server's console variables, which the module registers, reads and sets.
    var variables: ConsoleVariables

    /// The game's files.
    let files: GameFileSystem

    /// The clocks the module reads, and where checksum feeds come from.
    let environment: ServerEnvironment

    /// The 1,024 configstrings of the level.
    var configurationStrings = ConfigurationStrings()

    /// The map and the entities linked into it, or `nil` before a map is loaded.
    var world: ServerWorld?

    /// Where a bytecode module's entities and players are, once it has said so.
    var layout = GameStateLayout()

    /// A slot for each client the server can have.
    var clients: [ServerClient] = []

    /// What the level is doing.
    var state = ServerState.dead

    /// A Boolean value that indicates whether a `map_restart` is restarting the level, during which changed
    /// configstrings still go to the clients (`sv.restarting`).
    var isRestarting = false

    /// The state of each entity when the level started, which clients get with the game state, or `nil` for an
    /// entity that wasn't linked then (`svEntity_t.baseline`).
    var baselines = [EntityState?](repeating: nil, count: EntityState.maximumCount)

    /// The map's entity text, which the module reads a word at a time.
    var entityText = ScriptTokenizer(bytes: [])

    /// The level's entity text from its start, which ``entityText`` goes back to whenever the game starts, a
    /// `map_restart` included (`CM_EntityString`, `cm_load.c`).
    var levelEntityText = ScriptTokenizer(bytes: [])

    /// The words of the command the module is asked to run.
    var arguments = CommandArguments(tokenizing: "")

    /// The commands the module gave the console, which the engine runs.
    private(set) var consoleCommands: [ConsoleCommand] = []

    /// The server's clock in milliseconds, which starts at zero when the server starts (`svs.time`).
    var time: Int32 = 0

    /// The number that tells clients which level a message is for: the engine's frame time when the level was
    /// spawned (`sv.serverId`).
    var serverID: Int32 = 0

    /// The ``serverID`` of the level before the last `map_restart`; messages for a number from it up to the current
    /// one are ignored rather than answered with the game state (`sv.restartedServerId`).
    var restartedServerID: Int32 = 0

    /// The number the level's pure checksums are mixed with, which clients get with the game state and which
    /// scrambles their moves (`sv.checksumFeed`).
    var checksumFeed: Int32 = 0

    /// The ``serverID`` of the level when ``checksumFeed`` was chosen, which a `map_restart` keeps; a client's
    /// proof of archives for an earlier level is ignored (`sv.checksumFeedServerId`).
    var checksumFeedServerID: Int32 = 0

    /// The server time, in milliseconds, of the next heartbeat to the master servers (`svs.nextHeartbeatTime`).
    ///
    /// A client joining an empty server, filling it or leaving it last sets it far in the past, so that the next
    /// frame sends one (Phase 15).
    var nextHeartbeatTime: Int32 = 0

    /// The bookkeeping of snapshots across all clients.
    var snapshots = SnapshotBuilder()

    /// The milliseconds the last frames gave the game that it hasn't run yet, less than one step of `sv_fps`
    /// (`sv.timeResidual`); spawning a level clears it.
    var timeResidual: Int32 = 0

    /// The server time, in milliseconds, at which the level restarts with `map_restart 0`, or 0 for none
    /// (`sv.restartTime`); set when a game asks for a restart with a warmup.
    var restartTime: Int32 = 0

    /// The packets the server sent since they were last taken.
    private var outgoingPackets: [ServerPacket] = []

    /// The text printed since it was last taken.
    private var output = ""

    /// The bot library and what the server keeps for bots.
    var bots: ServerBots

    /// Creates the bridge of a server without a map.
    ///
    /// - Parameters:
    ///   - variables: The console variables.
    ///   - files: The game's files.
    ///   - environment: The clocks the module reads, and where checksum feeds come from.
    init(variables: ConsoleVariables, files: GameFileSystem, environment: ServerEnvironment) {
        self.variables = variables
        self.files = files
        self.environment = environment
        bots = ServerBots(files: files)
    }

    /// Prints text on the console (`Com_Printf`).
    ///
    /// - Parameter text: The text.
    func print(_ text: String) {
        printNotices()
        output += text
    }

    /// Prints text when `developer` is set (`Com_DPrintf`).
    ///
    /// - Parameter text: The text.
    func printDeveloper(_ text: String) {
        printNotices()
        if variables.integer("developer") != 0 { output += text }
    }

    /// Returns what was printed since the last time, and forgets it.
    ///
    /// The variables' warnings come first, as id prints them when they happen.
    ///
    /// - Returns: The text.
    func takeOutput() -> String {
        printNotices()
        defer { output = "" }
        return output
    }

    /// Prints the warnings the variables left, before anything printed after them.
    ///
    /// Notices for developers are printed only while `developer` is set, as id's `Com_DPrintf` prints them.
    func printNotices() {
        let isDeveloper = variables.integer("developer") != 0
        for notice in variables.takeNotices() where isDeveloper || !notice.isForDevelopers {
            output += notice.text
        }
    }

    /// Returns the commands for the console, and forgets them.
    ///
    /// - Returns: The commands in the order the module gave them.
    func takeConsoleCommands() -> [ConsoleCommand] {
        defer { consoleCommands = [] }
        return consoleCommands
    }

    /// Returns the packets the server sent, and forgets them.
    ///
    /// - Returns: The packets in the order they were sent.
    func takeOutgoingPackets() -> [ServerPacket] {
        defer { outgoingPackets = [] }
        return outgoingPackets
    }

    /// Sends a packet.
    ///
    /// - Parameter packet: The packet and where it goes.
    func send(_ packet: ServerPacket) { outgoingPackets.append(packet) }

    func perform(
        _ number: Int32, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
    ) throws(VMError.Reason) -> Int32 {
        if let call = SharedSystemCall(number: number, in: .game) {
            return try call.perform(arguments, in: &machine.memory)
        }
        do {
            if let call = GameImport(rawValue: number) { return try perform(call, arguments, in: &machine) }
            if let call = BotLibraryCall(number: number) {
                return try performBotLibraryCall(call, arguments, in: &machine)
            }
        } catch let error as VMError.Reason {
            throw error
        } catch let error as EngineError {
            throw .host(error)
        } catch {
            throw .host(.drop("\(error)"))
        }
        throw .host(.drop("Bad game system trap: \(number)"))
    }

    /// Carries out one of the game's own calls.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - machine: The machine that waits for the answer.
    /// - Returns: The answer, or zero for a call without one.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` for an error id's engine
    ///   reports.
    private func perform(
        _ call: GameImport, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        switch call {
        case .print, .error, .milliseconds, .registerVariable, .updateVariable, .setVariable, .variableInteger,
            .variableText, .argumentCount, .argument, .consoleCommand, .realTime, .snapVector:
            return try performConsoleCall(call, arguments, in: &machine.memory)
        case .openFile, .readFile, .writeFile, .closeFile, .listFiles, .seekFile:
            return try performFileCall(call, arguments, in: &machine.memory)
        case .locateGameData, .setMapModel, .trace, .traceCapsule, .pointContents, .isInPotentiallyVisibleSet,
            .isInPotentiallyVisibleSetIgnoringPortals, .adjustAreaPortal, .areasConnected, .linkEntity,
            .unlinkEntity, .entitiesInBox, .entityContact, .entityContactCapsule:
            return try performWorldCall(call, arguments, in: &machine.memory)
        case .dropClient, .serverCommand, .setConfigurationString, .configurationString, .userInfo, .setUserInfo,
            .serverInfo, .allocateBotClient, .freeBotClient, .userCommand, .entityToken, .createDebugPolygon,
            .deleteDebugPolygon:
            return try performServerCall(call, arguments, in: &machine)
        }
    }

    /// Records a command for the console.
    ///
    /// - Parameter command: The command.
    func add(_ command: ConsoleCommand) { consoleCommands.append(command) }
}

/// What a level is doing (`serverState_t`, `server.h`).
enum ServerState: Int, Sendable {
    /// There is no level.
    case dead = 0

    /// The level is being spawned: configstrings set now go to no client.
    case loading = 1

    /// The level runs.
    case game = 2
}
