// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Quake3Foundation
import Testing

@testable import Quake3Audio

/// The port's half of T12.9: a ``DirectedSoundSystem`` playing through PHASE, driven by the sound calls ioquake3's
/// client made in `Reference/captures/openal.txt`.
///
/// `Reference/audio.py` writes the capture: ioquake3's client playing `four.dm_68` as a timedemo through its OpenAL
/// back end, each sound call as a row, a `clock` row whenever the client's clock moved, and after each `update` a
/// `listener` row and a `source` row for each of its OpenAL sources. The replay makes the same calls at the same
/// times, with the sound numbers the port gives the same names.
///
/// ```swift
/// let replay = try OpenALReplay(files: files)
/// try replay.run(["start", "5", "1", "12", "-", "-", "-"])
/// ```
final class OpenALReplay {
    /// The client's clock in milliseconds, as the capture's `clock` rows give it.
    let clock = ManualClock()

    /// The output under test, playing on the Mac's audio device.
    let output: PHASEAudioOutput

    /// The sound system under test.
    let sound: DirectedSoundSystem

    /// The port's number for each of ioquake3's sound numbers.
    var handles: [Int32: Int32] = [:]

    /// The entities that declared a real loop since the last update, whose loops keep id's quieter volume.
    var realLoops: Set<Int32> = []

    /// The capture's `setting` rows: the client's variables, ioquake3's distance settings among them.
    var settings: [String: String] = [:]

    /// The sounds the director refused to start since the last update, under id's limits on copies of a sound, as
    /// `sound entity channel` in the capture's numbers, with entity -1 for a sound ioquake3 plays at the listener.
    var refused: Set<String> = []

    /// The entity the listener is, as the last respatialisation gave it.
    var listenerEntity: Int32 = -1

    /// A Boolean value that indicates whether the client has placed the listener yet; before it does, ioquake3's
    /// listener is OpenAL's default and the port's at the origin facing along x.
    var hasListener = false

    /// Creates a replay whose sound system has started in spatial mode at the default settings.
    ///
    /// - Parameter files: The retail files, which the sounds are read from.
    /// - Throws: `EngineError` when PHASE does not start.
    init(files: GameFileSystem) throws {
        let output = try PHASEAudioOutput(mode: .spatial)
        let clock = clock
        self.output = output
        sound = DirectedSoundSystem(
            read: { path throws(MalformedDataError) in try files.contents(of: path) }, output: output,
            milliseconds: { clock.now })
        sound.start()
    }

    /// Returns the whole number in a field.
    ///
    /// - Parameter field: The field's text, in decimal.
    /// - Returns: The number.
    /// - Throws: An `Issue` when the field is not a number.
    static func integer(_ field: String) throws -> Int32 { try #require(Int32(field)) }

    /// Returns the vector in three fields, or `nil` for the reference's `-` (no vector).
    ///
    /// - Parameters:
    ///   - fields: A row's fields.
    ///   - start: The first of the three.
    /// - Returns: The vector, or `nil` when the first field is `-`.
    /// - Throws: An `Issue` when a field is not a number.
    static func vector(_ fields: [String], at start: Int) throws -> Vector3? {
        guard fields[start] != "-" else { return nil }
        let numbers = try (start..<start + 3).map { index in try #require(Float(fields[index])) }
        return Vector3(numbers[0], numbers[1], numbers[2])
    }

    /// Returns the vector in three fields, which the row must have.
    ///
    /// - Parameters:
    ///   - fields: A row's fields.
    ///   - start: The first of the three.
    /// - Returns: The vector.
    /// - Throws: An `Issue` when a field is missing or not a number.
    static func required(_ fields: [String], at start: Int) throws -> Vector3 {
        try #require(try vector(fields, at: start))
    }

    /// Returns the port's number for one of ioquake3's sound numbers.
    ///
    /// - Parameter field: ioquake3's number, in decimal.
    /// - Returns: The port's number for the same name.
    /// - Throws: An `Issue` when the number was never registered.
    func handle(_ field: String) throws -> Int32 { try #require(handles[try Self.integer(field)]) }

    /// Makes one of the capture's sound calls on the sound system.
    ///
    /// - Parameter fields: The row's fields: the call's name, then its arguments as `sq3_openal.c` writes them.
    /// - Throws: `EngineError` from registration, or an `Issue` for a field that does not read.
    func run(_ fields: [String]) throws {
        switch fields[0] {
        case "setting":
            settings[fields[1]] = fields[2]
        case "clock":
            clock.now = try Self.integer(fields[1])
        case "register":
            handles[try Self.integer(fields[2])] = try sound.register(fields[1], isCompressed: false)
        case "beginregistration":
            sound.beginRegistration()
        case "start":
            try start(fields)
        case "local":
            sound.startLocalSound(try handle(fields[1]), channel: try Self.integer(fields[2]))
        case "stopall":
            sound.stopAllSounds()
        case "disable":
            sound.disable()
        case "clearbuffer":
            sound.clearBuffer()
        case "update":
            sound.update()
        default:
            try runEntityCall(fields)
        }
    }

    /// Starts a sound as a `start` row says, and notes it when the director refuses it.
    ///
    /// - Parameter fields: The row's fields: entity, entity channel, sound, then the origin or `-` three times.
    /// - Throws: An `Issue` for a field that does not read.
    func start(_ fields: [String]) throws {
        let entity = try Self.integer(fields[1])
        let origin = try Self.vector(fields, at: 4)
        let number = try handle(fields[3])
        sound.startSound(number, at: origin, entity: entity, channel: try Self.integer(fields[2]))
        let isStarted = sound.director.channels.contains { channel in
            channel.sound == SoundHandle(number) && channel.entity == entity && channel.allocationTime == clock.now
        }
        if !isStarted {
            let shown = origin == nil && entity == listenerEntity ? -1 : entity
            refused.insert("\(fields[3]) \(shown) \(fields[2])")
        }
    }

    /// Makes one of the calls about entities: loops, their clearing and stopping, positions and the listener.
    ///
    /// - Parameter fields: The row's fields; a row of another kind, such as `listener` or `source`, is ignored.
    /// - Throws: An `Issue` for a field that does not read.
    func runEntityCall(_ fields: [String]) throws {
        switch fields[0] {
        case "loop", "realloop":
            let entity = try Self.integer(fields[1])
            let isReal = fields[0] == "realloop"
            sound.addLoopingSound(
                try handle(fields[2]), entity: entity, origin: try Self.required(fields, at: 3),
                velocity: try Self.required(fields, at: 6), isReal: isReal)
            if isReal { realLoops.insert(entity) } else { realLoops.remove(entity) }
        case "clear":
            sound.clearLoopingSounds(killingAll: try Self.integer(fields[1]) != 0)
        case "stoploop":
            sound.stopLoopingSound(entity: try Self.integer(fields[1]))
        case "position":
            sound.updateEntityPosition(entity: try Self.integer(fields[1]), origin: try Self.required(fields, at: 2))
        case "respatialize":
            let axis = Axis(
                forward: try Self.required(fields, at: 5), left: try Self.required(fields, at: 8),
                up: try Self.required(fields, at: 11))
            listenerEntity = try Self.integer(fields[1])
            sound.respatialize(
                entity: listenerEntity, origin: try Self.required(fields, at: 2), axis: axis,
                isUnderwater: try Self.integer(fields[14]) != 0)
            hasListener = true
        default:
            // `listener` and `source` rows are the comparison's.
            break
        }
    }

    /// Returns one of ioquake3's numeric settings, as the capture recorded it.
    ///
    /// - Parameter name: The variable's name, such as `s_alMaxDistance`.
    /// - Returns: Its value.
    /// - Throws: An `Issue` when the capture did not record it.
    func setting(_ name: String) throws -> Double { try #require(settings[name].flatMap(Double.init)) }

    /// Forgets the loops declared and the sounds refused in the frame that just ended.
    func endFrame() {
        refused = []
        realLoops = []
    }
}
