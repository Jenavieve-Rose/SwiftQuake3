// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Audio

/// T12.2: the director's decisions, call for call, against id's own sound rules.
///
/// `retail-director.txt` comes from id's client playing `four.dm_68` with `snd_dma.c` behind its sound calls
/// (`Reference/id/client_director.c`); `director-script.txt` from a script of calls that reaches what the recording
/// never does: running out of channels, stealing, id's read past the playing channels, drops and muting
/// (`director_script_steps` in `Reference/client.py`). Each `call` row is a sound call the client made; a `clock` row after it gives
/// the client's time when that call was made, if it moved; the `director` rows after it are the playing channels
/// the call changed, and after a respatialisation every loop channel. The test makes the same calls on a
/// ``SoundDirector`` with the sound card's position worked out from the same clock, writes the same rows, and
/// compares them in order.
@Suite("T12.2: the sound director against id's")
struct DirectorTraceTests {
    /// The messages id printed while running each fixture's calls: drops, and the colour code its out-of-range
    /// warnings print in place of their text.
    static let notices: [String: [String: Int]] = [
        "retail-director.txt": [:], "director-script.txt": ["dropping sound\n": 13, "^3": 2],
    ]

    @Test(
        "The director starts, steals, frees and spatialises id's channels", .tags(.retailData),
        .enabled(if: RetailData.isAvailable, "Needs the retail data"),
        arguments: ["retail-director.txt", "director-script.txt"])
    func directorTrace(fixture: String) throws {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        var replay = DirectorReplay(
            registry: SoundRegistry(read: { path throws(MalformedDataError) in try files.contents(of: path) }))
        var expected: [String] = []
        var pending: [String]?
        for line in try ReferenceTrace.lines(ofFixture: fixture) {
            let fields = ReferenceTrace.fields(of: line)
            switch fields[0] {
            case "clock":
                replay.time = try DirectorReplay.integer(fields[1])
            case "call":
                if let call = pending { try replay.run(call) }
                pending = fields
                expected.append(String(line))
            default:
                if let call = pending { try replay.run(call) }
                pending = nil
                expected.append(String(line))
            }
        }
        if let call = pending { try replay.run(call) }
        #expect(replay.rows.count == expected.count)
        if let index = replay.rows.indices.first(where: { $0 < expected.count && replay.rows[$0] != expected[$0] }) {
            let context = expected[max(0, index - 8)...index].joined(separator: "\n")
            Issue.record("Row \(index + 1): got \(replay.rows[index])\nexpected, with the rows before:\n\(context)")
        }
        let counts = Dictionary(replay.director.takeNotices().map { ($0.text, 1) }, uniquingKeysWith: +)
        #expect(counts == Self.notices[fixture])
    }
}

/// The port's half of T12.2: a ``SoundDirector`` and its registry driven by the reference's sound calls, writing
/// the reference's rows.
///
/// The rows are those `client_director.c` writes: each call's own line, then a `director` row for each playing
/// channel that changed, and after a respatialisation the number of loop channels and a row for each.
///
/// ```swift
/// var replay = DirectorReplay(registry: registry)
/// replay.time = 250
/// try replay.run(["call", "sound", "update"])
/// ```
struct DirectorReplay {
    /// The sounds the calls register, numbered as id numbers them.
    var registry: SoundRegistry

    /// The director under test.
    var director = SoundDirector()

    /// The client's time in milliseconds (`cls.realtime`), which is the engine's clock and the card's position.
    var time: Int32 = 0

    /// The frames finished so far (`cls.framecount`): one for each update, which the client makes once a frame.
    var frame: Int32 = 0

    /// The rows written so far, as trace lines.
    var rows: [String] = []

    /// Each playing channel's last row, to write only the changes.
    var channelRows: [String]

    /// Creates a replay whose director has started, as `client_director.c` starts id's.
    ///
    /// - Parameter registry: The sounds, read from the retail files.
    init(registry: SoundRegistry) {
        self.registry = registry
        director.start()
        channelRows = director.channels.map(Self.row)
    }

    /// Returns a channel's fields as `client_director.c` writes them: `free`, or its sound, entity, entity channel,
    /// allocation time, start sample, volumes and whether its origin is fixed.
    ///
    /// - Parameter channel: The channel.
    /// - Returns: The fields joined by tabs.
    static func row(_ channel: SoundChannel) -> String {
        guard let sound = channel.sound else { return "free" }
        return [
            sound.rawValue, channel.entity, channel.entityChannel, channel.allocationTime, channel.startSample,
            channel.leftVolume, channel.rightVolume, channel.hasFixedOrigin ? 1 : 0,
        ].map(String.init).joined(separator: "\t")
    }

    /// Returns a field as a whole number.
    ///
    /// - Parameter field: The field's text, in decimal.
    /// - Returns: The number.
    /// - Throws: An `Issue` when the field is not a number.
    static func integer(_ field: String) throws -> Int32 { try #require(Int32(field)) }

    /// Returns the vector held in three fields of float bits.
    ///
    /// - Parameters:
    ///   - fields: A call's fields.
    ///   - start: The first of the three.
    /// - Returns: The vector.
    /// - Throws: An `Issue` when a field is not eight hexadecimal digits.
    static func vector(_ fields: [String], at start: Int) throws -> Vector3 {
        let words = try (start..<start + 3).map { index in try #require(UInt32(fields[index], radix: 16)) }
        return Vector3(Float(bitPattern: words[0]), Float(bitPattern: words[1]), Float(bitPattern: words[2]))
    }

    /// The card's position for the client's time: the 8,192-sample chunks played at 44,100 samples a second, both
    /// channels counted (`SNDDMA_GetDMAPos` in `client_director.c`).
    var dmaPosition: Int32 { MixerClock.position(afterMilliseconds: time) }

    /// Makes a sound call on the director and writes the rows it leads to.
    ///
    /// - Parameter fields: The call's fields: `call`, `sound`, the call's name, then its arguments.
    /// - Throws: The director's `EngineError`, or an `Issue` for a field that does not read.
    mutating func run(_ fields: [String]) throws {
        rows.append(ReferenceTrace.line(of: fields))
        let name = fields[2]
        switch name {
        case "beginregistration":
            try registry.beginRegistration()
            director.beginRegistration()
        case "register":
            _ = try registry.register(fields[3])
        case "start":
            let origin = fields[3] == "none" ? nil : try Self.vector(fields, at: 3)
            let rest = origin == nil ? 4 : 6
            try director.startSound(
                SoundHandle(try Self.integer(fields[rest + 2])), at: origin, entity: try Self.integer(fields[rest]),
                channel: try Self.integer(fields[rest + 1]), milliseconds: time, registry: registry)
        case "startlocal":
            try director.startLocalSound(
                SoundHandle(try Self.integer(fields[3])), channel: try Self.integer(fields[4]), milliseconds: time,
                registry: registry)
        case "stopall", "clearbuffer":
            director.stopAllSounds()
        case "disable":
            director.disable()
        case "update":
            director.update(dmaPosition: dmaPosition, registry: registry)
            frame += 1
        default:
            try runEntityCall(name, fields)
        }
        writeChanges(call: name, loops: name == "respatialize")
    }

    /// Makes one of the director's calls about entities: the listener, positions and loops.
    ///
    /// - Parameters:
    ///   - name: The call's name.
    ///   - fields: The call's fields: `call`, `sound`, the name, then its arguments.
    /// - Throws: An `Issue` for a field that does not read.
    mutating func runEntityCall(_ name: String, _ fields: [String]) throws {
        switch name {
        case "respatialize":
            let axis = Axis(
                forward: try Self.vector(fields, at: 7), left: try Self.vector(fields, at: 10),
                up: try Self.vector(fields, at: 13))
            director.respatialize(
                entity: try Self.integer(fields[3]), head: try Self.vector(fields, at: 4), axis: axis,
                milliseconds: time)
        case "entityposition":
            try director.updateEntityPosition(try Self.integer(fields[3]), origin: try Self.vector(fields, at: 4))
        case "addloop":
            director.addLoopingSound(
                SoundHandle(try Self.integer(fields[10])), entity: try Self.integer(fields[3]),
                origin: try Self.vector(fields, at: 4), velocity: try Self.vector(fields, at: 7), frame: frame,
                registry: registry)
        case "addrealloop":
            director.addRealLoopingSound(
                SoundHandle(try Self.integer(fields[10])), entity: try Self.integer(fields[3]),
                origin: try Self.vector(fields, at: 4), velocity: try Self.vector(fields, at: 7), registry: registry)
        case "stoploop":
            director.stopLoopingSound(entity: try Self.integer(fields[3]))
        case "clearloops":
            director.clearLoopingSounds(killingAll: try Self.integer(fields[3]) != 0)
        default:
            // Music, raw samples and the sound system's own start: not the director's.
            break
        }
    }

    /// Writes a row for each playing channel that changed, then, if asked, the loop channels.
    ///
    /// - Parameters:
    ///   - call: The call's name, which starts each row.
    ///   - loops: Whether to write the loop channels too.
    mutating func writeChanges(call: String, loops: Bool) {
        for (index, channel) in director.channels.enumerated() {
            let row = Self.row(channel)
            guard row != channelRows[index] else { continue }
            channelRows[index] = row
            rows.append("director\t\(call)\t\(index)\t\(row)")
        }
        guard loops else { return }
        rows.append("director\t\(call)\tloops\t\(director.loopChannelCount)")
        for index in 0..<director.loopChannelCount {
            let loop = director.loopChannels[index]
            let fields = [
                "director", call, "loop", String(index), String(loop.sound?.rawValue ?? 0), String(loop.leftVolume),
                String(loop.rightVolume), loop.isDoppler ? "1" : "0",
                loop.dopplerScale.bitPattern.eightHexadecimalDigits,
                loop.oldDopplerScale.bitPattern.eightHexadecimalDigits,
            ]
            rows.append(fields.joined(separator: "\t"))
        }
    }
}
