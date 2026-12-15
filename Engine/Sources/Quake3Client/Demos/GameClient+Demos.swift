// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Networking

extension GameClient {
    /// The protocols whose demos the client plays, in the order it tries them (`demo_protocols`, `cl_main.c`).
    static let demoProtocols: [Int32] = [66, 67, 68]

    /// Plays a demo: disconnects, opens the file and reads it up to the first snapshot (`CL_PlayDemo_f`).
    ///
    /// A name ending in `.dm_` and a known protocol is opened as it is; otherwise each protocol's extension is
    /// tried in turn.
    ///
    /// ```swift
    /// client.addCommandText("demo four.dm_68\n")
    /// ```
    ///
    /// - Parameter arguments: The command: `demo <name>`.
    /// - Throws: `EngineError.drop(_:)` when no file is found or the demo is damaged.
    func playDemo(_ arguments: CommandArguments) throws(EngineError) {
        guard arguments.count == 2 else { return print("playdemo <demoname>\n") }
        try setVariable("sv_killserver", to: "1")
        try disconnect(showingMainMenu: true)
        let argument = arguments[1]
        let bytes = Array(argument.gameBytes)
        var found: (path: String, handle: GameFileHandle?)
        let tail = bytes.suffix(6)
        if bytes.count > 6, tail.first == UInt8(ascii: "."),
            tail.dropFirst().first?.lowercasedASCII == UInt8(ascii: "d"),
            tail.dropFirst(2).first?.lowercasedASCII == UInt8(ascii: "m"), tail.dropFirst(3).first == UInt8(ascii: "_")
        {
            let version = String(gameBytes: tail.dropFirst(4)).integerPrefix
            if Self.demoProtocols.contains(version) {
                let path = "demos/\(argument)"
                found = (path, try files.openKeptAcrossRestarts(path)?.handle)
            } else {
                print("Protocol \(version) not supported for demos\n")
                found = try findDemo(String(gameBytes: bytes.dropLast(6)))
            }
        } else {
            found = try findDemo(argument)
        }
        guard let handle = found.handle else { throw .drop("couldn't open \(found.path)") }
        closeConsole()
        state = .connected
        connection.demo = DemoPlayback(name: argument, handle: handle)
        serverName = argument
        while state >= .connected, state < .primed { try readDemoMessage() }
        connection.isFirstDemoFrameSkipped = false
    }

    /// Returns the first demo of a name with one of the known protocols' extensions (`CL_WalkDemoExt`).
    ///
    /// - Parameter name: The name without an extension.
    /// - Returns: The last path tried and the open file, or `nil` for none.
    /// - Throws: `EngineError` when the file system runs out of handles.
    private func findDemo(_ name: String) throws(EngineError) -> (path: String, handle: GameFileHandle?) {
        var path = ""
        for version in Self.demoProtocols {
            path = "demos/\(name).dm_\(version)"
            if let file = try files.openKeptAcrossRestarts(path) {
                print("Demo file: \(path)\n")
                return (path, file.handle)
            }
            print("Not found: \(path)\n")
        }
        return (path, nil)
    }

    /// Reads and parses the demo's next message, or ends the demo (`CL_ReadDemoMessage`).
    ///
    /// - Throws: `EngineError.drop(_:)` for a message longer than a message can be, or one that stops the level.
    func readDemoMessage() throws(EngineError) {
        guard let demo = connection.demo else { return try completeDemo() }
        let header = try files.read(upTo: 8, from: demo.handle)
        guard header.count >= 4 else { return try completeDemo() }
        connection.serverMessageSequence = Self.littleEndianWord(header, at: 0)
        guard header.count == 8 else { return try completeDemo() }
        let length = Self.littleEndianWord(header, at: 4)
        guard length != -1 else { return try completeDemo() }
        guard length <= MessageWriter.maximumSize else { throw .drop("CL_ReadDemoMessage: demoMsglen > MAX_MSGLEN") }
        let body = try files.read(upTo: max(Int(length), 0), from: demo.handle)
        guard length >= 0, body.count == Int(length) else {
            print("Demo file was truncated.\n")
            return try completeDemo()
        }
        connection.lastPacketTime = realTime
        try parseServerMessage(body)
    }

    /// Returns the 32-bit little-endian number at a place in some bytes.
    ///
    /// - Parameters:
    ///   - bytes: The bytes, at least four from `offset`.
    ///   - offset: The number's first byte.
    /// - Returns: The number.
    private static func littleEndianWord(_ bytes: [UInt8], at offset: Int) -> Int32 {
        Int32(bitPattern: bytes[offset..<offset + 4].reversed().reduce(0) { $0 << 8 | UInt32($1) })
    }

    /// Returns a number as the four little-endian bytes a demo file holds it in.
    ///
    /// - Parameter value: The number.
    /// - Returns: Its bytes, lowest first.
    private static func littleEndian(_ value: Int32) -> [UInt8] {
        (0..<4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }

    /// Ends the demo: prints the timing of a `timedemo`, disconnects and runs `nextdemo` (`CL_DemoCompleted`).
    ///
    /// - Throws: `EngineError` when the modules fail while the client disconnects, or `nextdemo` fails.
    private func completeDemo() throws(EngineError) {
        if variables.integer("timedemo") != 0 {
            let time = environment.milliseconds() &- connection.timeDemoStart
            if time > 0 {
                let frames = connection.timeDemoFrames
                let rate = Double(frames) * 1000.0 / Double(time)
                let seconds = (Double(time) / 1000.0).fixedPointText(fractionDigits: 1, width: 3)
                print("\(frames) frames, \(seconds) seconds: \(rate.fixedPointText(fractionDigits: 1, width: 3)) fps\n")
            }
        }
        try disconnect(showingMainMenu: true)
        let next = String(variables.string("nextdemo").prefix(1023))
        printDeveloper("CL_NextDemo: \(next)\n")
        guard !next.isEmpty else { return }
        try setVariable("nextdemo", to: "")
        shell.addCommandText(next)
        shell.addCommandText("\n")
        try shell.executeCommandBuffer()
    }

    /// Starts recording a demo of the level from now: the game state as the client has it, then every message
    /// (`CL_Record_f`).
    ///
    /// - Parameter arguments: The command: `record [name]`.
    /// - Throws: `EngineError` when the file can't be written.
    func record(_ arguments: CommandArguments) throws(EngineError) {
        guard arguments.count <= 2 else { return print("record <demoname>\n") }
        if let recording = connection.recording {
            if !recording.isSinglePlayer { print("Already recording.\n") }
            return
        }
        guard state == .active else { return print("You must be in a level to record.\n") }
        if variables.number("g_synchronousClients") == 0 {
            print("^3WARNING: You should set 'g_synchronousClients 1' for smoother demo recording\n")
        }
        var name = arguments.count == 2 ? arguments[1] : ""
        var path = "demos/\(name).dm_68"
        if arguments.count < 2 {
            for number in 0...9999 {
                name = "demo" + number.paddedText(width: 4, with: "0")
                path = "demos/\(name).dm_68"
                guard let contents = try? files.contents(of: path), !contents.isEmpty else { break }
            }
        }
        print("recording to \(path).\n")
        guard let file = try files.open(path, for: .writing) else { return print("ERROR: couldn't open.\n") }
        connection.recording = DemoRecording(
            name: name, handle: file.handle, isSinglePlayer: variables.number("ui_recordSPDemo") != 0)
        connection.isDemoWaiting = true
        var message = MessageWriter()
        message.write(connection.reliableSequence)
        message.write(ServerMessageKind.gameState.rawValue)
        message.write(connection.serverCommandSequence)
        for index in 0..<GameStateText.count where level.gameState.offsets[index] != 0 {
            message.write(ServerMessageKind.configurationString.rawValue)
            message.write(Int16(index))
            _ = message.write(level.gameState.string(at: index), limit: .big)
        }
        for baseline in level.baselines where baseline.number != 0 {
            message.write(ServerMessageKind.baseline.rawValue)
            message.write(baseline, from: EntityState(), isForced: true)
        }
        message.write(ServerMessageKind.end.rawValue)
        message.write(connection.clientNumber)
        message.write(connection.checksumFeed)
        message.write(ServerMessageKind.end.rawValue)
        let body: [UInt8]
        do throws(MessageError) {
            body = try message.finished()
        } catch {
            throw .drop("CL_Record_f: \(error)")
        }
        try files.write(
            Self.littleEndian(connection.serverMessageSequence &- 1) + Self.littleEndian(Int32(body.count)) + body,
            to: file.handle)
    }

    /// Ends the demo being recorded (`CL_StopRecord_f`).
    ///
    /// - Throws: `EngineError` when the file can't be written.
    func stopRecording() throws(EngineError) {
        guard let recording = connection.recording else { return print("Not recording a demo.\n") }
        try files.write(Self.littleEndian(Int32(-1)) + Self.littleEndian(Int32(-1)), to: recording.handle)
        files.close(recording.handle)
        connection.recording = nil
        print("Stopped demo.\n")
    }

    /// Adds a message from the server to the demo being recorded (`CL_WriteDemoMessage`).
    ///
    /// - Parameters:
    ///   - body: The message after the channel's header.
    ///   - sequence: The message's sequence number.
    func writeDemoMessage(_ body: [UInt8], sequence: Int32) {
        guard let recording = connection.recording else { return }
        _ = try? files.write(
            Self.littleEndian(sequence) + Self.littleEndian(Int32(body.count)) + body, to: recording.handle)
    }
}
