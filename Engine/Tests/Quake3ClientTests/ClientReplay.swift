// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Networking
import Quake3TestSupport
import Testing

@testable import Quake3Client

/// Plays a client script through the port's client, writing the rows the capture harness writes for id's
/// (`RunGameClientStep`, `Reference/id/client.c`), summarised as `Reference/client.py` summarises them.
///
/// The client draws into a ``RecordingRenderer`` and plays into a ``RecordingSoundSystem`` that share one
/// ``CallRecording``. After each frame the replay writes a `frame` row, a `snapshot` row for each slot of the
/// snapshot buffer that changed, a `usercmd` row for each new command and a `packet` row for each packet sent. The
/// calls of a frame become one `calls` row before its `frame` row, with their count and the CRC-32 of their lines as
/// the harness writes them; what was printed is left out, as the summary leaves it out.
///
/// ```swift
/// let replay = try ClientReplay(files: files)
/// for step in trace.steps { #expect(try replay.run(step) == step.rows) }
/// ```
final class ClientReplay {
    /// The client under test.
    let client: GameClient

    /// Where the renderer and the sound system write their calls.
    let recording = CallRecording()

    /// A Boolean value that indicates whether calls are summarised; a fixture made without them has no `calls` rows.
    let keepsCalls: Bool

    /// The checksum of each slot of the snapshot buffer when it was last written (`snapshotSums`).
    private var snapshotSums = [UInt32](repeating: 0, count: ClientLevel.snapshotCount)

    /// The number of the last command written (`lastCommand`).
    private var lastCommand: Int32 = 0

    /// The rows of the step being run.
    private var rows: [[String]] = []

    /// The calls not yet summarised, as the trace's escaped lines.
    private var calls: [String] = []

    /// Creates a replay whose client has not started.
    ///
    /// The variables the harness's host registers (`RegisterHostVariables`, `Reference/id/host.c`) and the ones its
    /// `clientinit` sets are made here, as the client finds them when it starts.
    ///
    /// - Parameters:
    ///   - files: The game's files, with id's archives only.
    ///   - keepsCalls: Whether the fixture summarises the renderer's and sound system's calls.
    ///   - isNativeClientGame: Whether the client runs the native cgame (`vm_cgame 0`) in place of the bytecode.
    /// - Throws: `EngineError` when a variable can't be made.
    init(files: GameFileSystem, keepsCalls: Bool = true, isNativeClientGame: Bool = false) throws {
        var variables = ConsoleVariables()
        for (name, value, flags) in Self.hostVariables {
            try variables.register(name, defaultValue: value, flags: flags)
        }
        if isNativeClientGame { try variables.set("vm_cgame", to: "0") }
        client = GameClient(
            files: files, renderer: RecordingRenderer(files: files, recording: recording),
            sound: RecordingSoundSystem(files: files, recording: recording), variables: variables)
        self.keepsCalls = keepsCalls
        // The harness's `main` and `mount` register the console's, the variables', the keys' and the files'
        // commands, as `Com_Init` does, before the client's own.
        client.shell.registerVariableCommands()
        client.shell.registerCommands()
        client.shell.registerKeyCommands()
        client.shell.registerFileCommands()
    }

    /// The host's variables and the harness's own, with their defaults and flags.
    static let hostVariables: [(String, String, ConsoleVariableFlags)] = [
        ("dedicated", "0", .latched), ("com_maxfps", "85", .archive), ("timescale", "1", [.cheat, .systemInfo]),
        ("fixedtime", "0", .cheat), ("com_showtrace", "0", .cheat), ("viewlog", "0", .cheat),
        ("com_speeds", "0", []), ("timedemo", "0", .cheat), ("com_cameraMode", "0", .cheat),
        ("sv_running", "0", .readOnly), ("cl_running", "0", .readOnly), ("journal", "0", .initialisation),
        ("com_dropsim", "0", .cheat), ("vm_cgame", "1", .archive), ("vm_ui", "1", .archive),
        ("net_qport", "1999", .initialisation), ("developer", "0", .temporary), ("cl_paused", "0", .readOnly),
        ("sv_paused", "0", .readOnly),
    ]

    /// Runs one step of the script.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows, as tab-separated fields.
    /// - Throws: `EngineError.fatal(_:)` when the client stops, as id's would.
    func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        rows = []
        switch step.verb {
        case "clientinit":
            try client.start()
            writeSnapshots(isWritten: false)
        case "clientcommand":
            client.shell.addCommandText(step.field(0) + "\n")
        case "clientframe":
            for _ in 0..<max(step.number(1), 1) {
                guard try guarded({ try client.shell.executeCommandBuffer() }),
                    try guarded({ try client.runFrame(milliseconds: Int32(step.number(0))) })
                else { break }
                writeRemotePackets()
                writeFrame()
                writeSnapshots(isWritten: true)
                writeCommandsAndPackets()
            }
        case "clientsend":
            for _ in 0..<max(step.number(1), 1) {
                guard try guarded({ try client.shell.executeCommandBuffer() }) else { break }
                let milliseconds = Int32(step.number(0))
                client.frameTime = milliseconds
                client.realFrameTime = milliseconds
                client.realTime &+= milliseconds
                client.level.serverTime &+= milliseconds
                client.eventTime = client.realTime
                guard try guarded({ try client.sendCommand() }) else { break }
                writeRemotePackets()
                writeFrame()
                writeCommandsAndPackets()
            }
        case "clientkey":
            let key = KeyCode(rawValue: UInt8(truncatingIfNeeded: step.number(0)))
            _ = try guarded { try client.keyEvent(key, isDown: step.number(1) != 0, time: UInt32(step.number(2))) }
        case "clientmouse":
            _ = try guarded { try client.mouseEvent(x: Int32(step.number(0)), y: Int32(step.number(1))) }
        case "clientjoystick":
            _ = try guarded { try client.joystickEvent(axis: Int32(step.number(0)), value: Int32(step.number(1))) }
        case "clientcmdvalue":
            client.setUserCommandValue(weapon: Int32(step.number(0)), sensitivity: Float(step.field(1)) ?? 0)
        case "fakeconnect":
            fakeConnect(step)
        default:
            Issue.record("Unknown verb \(step.verb)")
        }
        takeCalls()
        flushCalls()
        _ = client.takeOutput()
        return rows
    }

    /// Runs part of a step, handling an error as id's `Com_Error` does before its `longjmp`.
    ///
    /// The harness's `longjmp` leaves the step, so a step whose part failed runs no more of its frames.
    ///
    /// - Parameter body: The part.
    /// - Returns: `true` if the part ran without an error; otherwise, `false`.
    /// - Throws: `EngineError.fatal(_:)`, which stops the client.
    private func guarded(_ body: () throws -> Void) throws -> Bool {
        do {
            try body()
            return true
        } catch let error as EngineError {
            try client.recover(from: error)
            return false
        }
    }

    /// Puts the client in a game with no server, as `fakeconnect` does (`FakeConnect`).
    ///
    /// - Parameter step: The step: checksum feed, message, command sequence, server identity, server time and
    ///   `remote` for an internet address.
    private func fakeConnect(_ step: ReferenceTrace.Step) {
        let address: NetworkAddress =
            step.field(5) == "remote" ? .ipv4([192, 0, 2, 1], port: NetworkAddress.standardPort) : .loopback
        client.connection.serverAddress = address
        client.connection.channel = ClientChannel(
            version: client.networkProtocol, port: UInt16(truncatingIfNeeded: client.variables.integer("net_qport")),
            challenge: 0)
        client.connection.checksumFeed = Int32(step.number(0))
        client.connection.serverMessageSequence = Int32(step.number(1))
        client.connection.serverCommandSequence = Int32(step.number(2))
        client.level.serverID = Int32(step.number(3))
        client.level.serverTime = Int32(step.number(4))
        client.level.snapshot.serverTime = Int32(step.number(4))
        client.level.snapshot.messageNumber = client.connection.serverMessageSequence
        client.level.snapshot.isValid = true
        client.state = .active
        client.serverName = "localhost"
        lastCommand = client.level.commandNumber
    }

    /// Adds the calls recorded so far to the ones not yet summarised, escaped as the trace writes them.
    private func takeCalls() {
        guard keepsCalls else {
            _ = recording.takeLines()
            return
        }
        let lines = recording.takeLines().map { ReferenceTrace.line(of: ["call", $0]) }
        calls += lines
    }

    /// Writes the calls not yet summarised as one `calls` row: their count and the CRC-32 of their lines.
    private func flushCalls() {
        guard !calls.isEmpty else { return }
        var checksum = CRC32()
        checksum.update(with: Array(calls.joined(separator: "\n").utf8))
        rows.append(["calls", String(calls.count), checksum.value.eightHexadecimalDigits])
        calls = []
    }

    /// Writes the frame's calls, then the `frame` row (`WriteFrame`).
    private func writeFrame() {
        takeCalls()
        flushCalls()
        let level = client.level
        rows.append(
            [
                client.state.rawValue, client.realTime, level.serverTime, level.snapshot.messageNumber,
                level.snapshot.serverTime, client.connection.serverCommandSequence, client.connection.timeDemoFrames,
                client.keyCatchers.rawValue,
            ].map(String.init))
        rows[rows.count - 1].insert("frame", at: 0)
    }

    /// Writes a row for each slot of the snapshot buffer that changed since the last time (`WriteSnapshots`).
    ///
    /// - Parameter isWritten: Whether rows are written, or only the checksums kept.
    private func writeSnapshots(isWritten: Bool) {
        let level = client.level
        for index in 0..<ClientLevel.snapshotCount {
            let snapshot = level.snapshots[index]
            var entities: UInt32 = 0
            if snapshot.isValid, level.parsedEntityNumber &- snapshot.firstEntity < Int32(ClientLevel.parsedEntityCount)
            {
                for entity in 0..<Int(snapshot.numberOfEntities) {
                    let state = level.parsedEntities[
                        Int(snapshot.firstEntity &+ Int32(entity)) & (ClientLevel.parsedEntityCount - 1)]
                    entities ^= Self.checksum(state.layoutBytes) &+ UInt32(entity)
                }
            }
            let sum = Self.checksum(snapshot.layoutBytes) ^ entities
            guard sum != snapshotSums[index] else { continue }
            snapshotSums[index] = sum
            guard isWritten else { continue }
            rows.append(
                ["snapshot", String(index)]
                    + [
                        snapshot.isValid ? 1 : 0, snapshot.flags, snapshot.serverTime, snapshot.messageNumber,
                        snapshot.deltaNumber, snapshot.ping, snapshot.serverCommandNumber, snapshot.numberOfEntities,
                        snapshot.firstEntity,
                    ].map(String.init)
                    + [
                        Self.checksum(snapshot.areaMask).eightHexadecimalDigits,
                        Self.checksum(snapshot.player.layoutBytes).eightHexadecimalDigits,
                        entities.eightHexadecimalDigits,
                    ])
        }
    }

    /// Writes the packets sent to the internet, which the harness writes as they are sent (`Sys_SendPacket`).
    private var remotePackets: [[UInt8]] = []

    /// Moves the packets the client queued into the ones to write, writing those for the internet now.
    private func writeRemotePackets() {
        for (packet, address) in client.takeOutgoingPackets() {
            if address == .loopback {
                remotePackets.append(packet)
            } else {
                takeCalls()
                rows.append(["packet", String(packet.count), Self.checksum(packet).eightHexadecimalDigits])
            }
        }
    }

    /// Writes a row for each command made since the last step, then the packets sent over the loopback
    /// (`WriteCommandsAndPackets`).
    private func writeCommandsAndPackets() {
        let level = client.level
        if level.commandNumber < lastCommand { lastCommand = level.commandNumber }
        while lastCommand < level.commandNumber {
            let command = level.commands[Int(lastCommand &+ 1) & (ClientLevel.commandCount - 1)]
            rows.append(
                ["usercmd", String(lastCommand &+ 1), String(command.serverTime)]
                    + [command.angles.x, command.angles.y, command.angles.z, command.buttons].map(String.init)
                    + [String(command.weapon), String(command.forward), String(command.right), String(command.up)])
            lastCommand &+= 1
        }
        for packet in remotePackets {
            rows.append(["packet", String(packet.count), Self.checksum(packet).eightHexadecimalDigits])
        }
        remotePackets = []
    }

    /// Returns the CRC-32 of some bytes (`Checksum`).
    ///
    /// - Parameter bytes: The bytes.
    /// - Returns: The checksum.
    static func checksum(_ bytes: [UInt8]) -> UInt32 {
        var checksum = CRC32()
        checksum.update(with: bytes)
        return checksum.value
    }
}
