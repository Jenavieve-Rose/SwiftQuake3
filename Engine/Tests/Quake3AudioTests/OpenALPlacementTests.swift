// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing
import simd

@testable import Quake3Audio

/// T12.9: where the port places each sound, how fast it moves and how loud it is, frame by frame against what
/// ioquake3 gave OpenAL (design doc 12.9).
///
/// ``OpenALReplay`` makes the capture's sound calls; after each update the listener and every source ioquake3 was
/// playing are compared with ``PHASEAudioOutput/placedSources()``. A source ioquake3 plays is matched with the port's
/// sound of the same number from the same entity and channel (a loop by its entity); its relative flag, position and
/// velocity must be equal, and its gain, which ioquake3 split between `AL_GAIN` and OpenAL's clamped inverse
/// distance, must equal the port's whole gain.
///
/// Which sources are alive is not compared: ioquake3 frees a source when OpenAL says it stopped, on the audio
/// device's clock, while the timedemo runs as fast as the Mac draws, and the port frees a channel when id's mixer
/// has painted it. A sound newly started in a frame is alive in both, so every source that is new in ioquake3's
/// frame must be matched.
///
/// Four differences are the port's on purpose (`Reference/DIFFERENCES.md`), and the comparison allows for each:
/// - The director keeps id's limits on copies of a sound (`S_StartSound`): none twice from an entity within 50
///   milliseconds, no more than 4 at once (8 for the listener's entity). ioquake3 had none, so a new source the
///   director refused in that frame may be missing.
/// - The real loops keep id's volume of 90 out of 127.
/// - ioquake3 fades a sound beyond `s_alMaxDistance` (`S_AL_ScaleGain`) when it starts and then only if it follows
///   its entity; the port fades every sound every frame, as id did. The expected gain applies ioquake3's fade to the
///   source's base gain in every frame.
/// - In a loop's first frame ioquake3's `S_AL_SrcSetup` puts the source back at the world's origin, standing still;
///   the port places it at its entity from the start. Such a frame is compared on its relative flag only.
@Suite("T12.9: placement against ioquake3's OpenAL", .serialized, .tags(.audioDevice, .retailData))
struct OpenALPlacementTests {
    /// The capture `Reference/audio.py` leaves in `Reference/captures`, never committed.
    static let capture = URL(filePath: #filePath).deletingLastPathComponent().appending(
        path: "../../../Reference/captures/openal.txt"
    ).standardizedFileURL

    /// The positions' allowed difference, in units: both sides hold the same single-precision numbers.
    static let positionTolerance: Float = 1e-3

    /// The gains' allowed difference, 0 to 1: the port works the fade out in double precision, OpenAL in single.
    static let gainTolerance = 1e-5

    @Test(
        "Every playing source's position, velocity, gain and relative flag match OpenAL's, frame by frame",
        .enabled(if: RetailData.isAvailable, "Needs the retail data"),
        .enabled(
            if: FileManager.default.fileExists(atPath: capture.path),
            "Needs Reference/captures/openal.txt: run Scripts/parity.sh"))
    func placementMatchesOpenAL() throws {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        let replay = try OpenALReplay(files: files)
        defer { replay.sound.shutdown() }
        let text = try String(contentsOf: Self.capture, encoding: .utf8)
        var comparison = OpenALComparison()
        var frame: [[String]] = []
        for line in text.split(separator: "\n") {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            if fields[0] == "listener" || fields[0] == "source" {
                frame.append(fields)
                continue
            }
            if !frame.isEmpty {
                try comparison.compare(frame, with: replay)
                replay.endFrame()
                frame = []
            }
            try replay.run(fields)
        }
        if !frame.isEmpty { try comparison.compare(frame, with: replay) }
        print(
            "T12.9: \(comparison.frames) frames, \(comparison.matched) of \(comparison.playing) playing sources",
            "matched, \(comparison.newSources) new ones, \(comparison.refused) refused by id's limits")
        // The whole recording, a message a frame, with most of ioquake3's sources alive in the port too.
        #expect(comparison.frames == 750)
        #expect(comparison.matched * 10 > comparison.playing * 9 && comparison.newSources > 200)
        #expect(comparison.issues.isEmpty, "\(comparison.issues.prefix(12).joined(separator: "\n"))")
    }

    @Test(
        "A sound the listener's entity makes at a point is placed there in spatial mode, as ioquake3 did; classic plays it at the listener",
        arguments: [SpatialMode.spatial, .classic])
    func listenerSoundAtPoint(mode: SpatialMode) throws {
        let (sound, recording) = DirectedSoundSystemTests.system(clock: ManualClock())
        let menu = try sound.register("sound/misc/menu1.wav", isCompressed: false)
        sound.respatialize(entity: 3, origin: .zero, axis: .identity, isUnderwater: false)
        sound.startSound(menu, at: Vector3(256, 0, 0), entity: 3, channel: 1)
        sound.startSound(menu, at: nil, entity: 3, channel: 2)
        sound.update()
        let commands = try #require(recording.frames.last).commands
        let placements = commands.compactMap { command -> SoundPlacement? in
            if case .start(_, _, let placement) = command { placement } else { nil }
        }
        #expect(placements == [.listenerFixed(Vector3(256, 0, 0)), .listener])

        let output = try PHASEAudioOutput(mode: mode)
        defer { output.shutdown() }
        var frame = PHASESmokeTests.emptyFrame()
        frame.listenerEntity = 3
        output.load([
            AudioFrame.NewSound(handle: SoundHandle(1), sample: PHASESmokeTests.tone(frequency: 330, seconds: 1))
        ])
        frame.commands = [.start(channel: 95, sound: SoundHandle(1), placement: .listenerFixed(Vector3(256, 0, 0)))]
        frame.channelOrigins[95] = Vector3(256, 0, 0)
        output.play(frame)
        let placed = try #require(output.placedSources().first)
        #expect(placed.isRelative == (mode == .classic))
        if mode == .spatial { #expect(simd_distance(placed.position, Vector3(256, 0, 0)) < 1e-3) }
    }
}

/// The running comparison of T12.9: the frames and sources seen and every disagreement found.
///
/// ```swift
/// var comparison = OpenALComparison()
/// try comparison.compare(rows, with: replay)
/// #expect(comparison.issues.isEmpty)
/// ```
struct OpenALComparison {
    /// The frames compared.
    var frames = 0

    /// The sources ioquake3 was playing, over all frames.
    var playing = 0

    /// The playing sources the port also had.
    var matched = 0

    /// The sources that were new in their frame, all of which the port must have had unless its director refused
    /// them.
    var newSources = 0

    /// The new sources the port's director refused under id's limits on copies of a sound.
    var refused = 0

    /// The disagreements, each naming its frame and source.
    var issues: [String] = []

    /// The keys of the previous frame's playing sources, to tell the new ones.
    var previousKeys: Set<String> = []

    /// Compares one frame's `listener` and `source` rows with what the replay's output placed.
    ///
    /// - Parameters:
    ///   - rows: The frame's rows, split into fields.
    ///   - replay: The replay, just after its update.
    /// - Throws: An `Issue` for a field that does not read.
    mutating func compare(_ rows: [[String]], with replay: OpenALReplay) throws {
        frames += 1
        let listener = try #require(rows.first { $0[0] == "listener" })
        let origin = try OpenALReplay.required(listener, at: 1)
        guard replay.hasListener else { return }
        let placed = replay.output.listenerPlacement
        let forward = try OpenALReplay.required(listener, at: 4)
        let up = try OpenALReplay.required(listener, at: 7)
        if simd_distance(placed.origin, origin) > OpenALPlacementTests.positionTolerance
            || simd_distance(placed.forward, forward) > 1e-5 || simd_distance(placed.up, up) > 1e-5
        {
            issues.append("frame \(frames): listener \(placed) against \(listener)")
        }
        let sources = replay.output.placedSources()
        var keys: Set<String> = []
        for row in rows where row[0] == "source" && row[7] == "1" {
            playing += 1
            let key = row[1...6].joined(separator: " ")
            keys.insert(key)
            try compare(row, isNew: !previousKeys.contains(key), with: sources, listener: origin, replay: replay)
        }
        previousKeys = keys
    }

    /// Compares one source ioquake3 was playing with the port's sounds of the same frame.
    ///
    /// - Parameters:
    ///   - row: ioquake3's `source` row.
    ///   - isNew: Whether the source was not playing in the previous frame.
    ///   - sources: What the port placed in the frame.
    ///   - listener: Where ioquake3's listener was.
    ///   - replay: The replay, for sound numbers, channels, real loops and refusals.
    /// - Throws: An `Issue` for a field that does not read.
    mutating func compare(
        _ row: [String], isNew: Bool, with sources: [PlacedSource], listener: Vector3, replay: OpenALReplay
    ) throws {
        if isNew { newSources += 1 }
        let position = try OpenALReplay.required(row, at: 9)
        let isOriginLoop = isNew && row[5] == "1" && position == .zero
        // A sound at a point is the same sound only at the same point: another is an instance one side freed.
        let candidates = try sources.filter { source in
            try Self.matches(source, row, replay: replay)
                && (source.isRelative || isOriginLoop
                    || simd_distance(source.position, position) <= OpenALPlacementTests.positionTolerance)
        }
        guard !candidates.isEmpty else {
            if isNew, replay.refused.contains(row[2...4].joined(separator: " ")) {
                refused += 1
            } else if isNew {
                issues.append("frame \(frames): no source for new \(row.joined(separator: " "))")
            }
            return
        }
        matched += 1
        if isOriginLoop {
            // A new loop that S_AL_SrcSetup moved back to the world's origin.
            if !candidates.contains(where: { $0.isRelative == (row[16] == "1") }) {
                issues.append("frame \(frames): \(candidates) not relative as \(row.joined(separator: " "))")
            }
            return
        }
        let expected = try Self.expected(row, listener: listener, replay: replay)
        if !candidates.contains(where: { Self.agrees($0, expected) }) {
            issues.append("frame \(frames): \(candidates) against \(expected), row \(row.joined(separator: " "))")
        }
    }

    /// Returns `true` if a port's sound is the same sound as one of ioquake3's sources; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - source: The port's sound.
    ///   - row: ioquake3's `source` row.
    ///   - replay: The replay, for the sound numbers and the director's channels.
    /// - Returns: Whether the sound, the loop's entity, or the channel's entity and entity channel agree.
    /// - Throws: An `Issue` for a field that does not read.
    static func matches(_ source: PlacedSource, _ row: [String], replay: OpenALReplay) throws -> Bool {
        guard source.sound == SoundHandle(try replay.handle(row[2])) else { return false }
        let entity = try OpenALReplay.integer(row[3])
        switch source.owner {
        case .loop(let owner):
            return row[5] == "1" && owner == entity
        case .channel(let number):
            guard row[5] == "0" else { return false }
            let channel = replay.sound.director.channels[number]
            let isLocal = row[6] == "1"
            // ioquake3 gives a sound it plays at the listener no entity.
            return channel.entityChannel == (try OpenALReplay.integer(row[4]))
                && (isLocal ? source.isRelative : channel.entity == entity)
        }
    }

    /// Returns what the port should have placed for one of ioquake3's sources.
    ///
    /// The gain is the source's base gain (`curGain`: `s_alGain` times `s_volume`) faded as `S_AL_ScaleGain` fades
    /// it beyond `s_alMaxDistance` over `s_alGraceDistance`, times OpenAL's clamped inverse distance
    /// (`AL_INVERSE_DISTANCE_CLAMPED`, with the source's own reference distance and rolloff), times id's 90/127 for a
    /// real loop. A relative source's gain is `AL_GAIN` as it is.
    ///
    /// - Parameters:
    ///   - row: ioquake3's `source` row.
    ///   - listener: Where ioquake3's listener was.
    ///   - replay: The replay, for the frame's real loops.
    /// - Returns: The expected placement, owned by nothing in particular.
    /// - Throws: An `Issue` for a field that does not read.
    static func expected(_ row: [String], listener: Vector3, replay: OpenALReplay) throws -> PlacedSource {
        let isRelative = row[16] == "1"
        let position = try OpenALReplay.required(row, at: 9)
        var gain = try #require(Double(row[15]))
        if !isRelative {
            let reference = try #require(Double(row[18]))
            let rolloff = try #require(Double(row[17]))
            let distance = Double(simd_distance(position, listener))
            let beyond = distance - (try replay.setting("s_alMaxDistance"))
            let grace = try replay.setting("s_alGraceDistance")
            let scale = beyond <= 0 ? 1 : beyond >= grace ? 0 : 1 - beyond / grace
            let clamped = max(distance, reference)
            gain = try #require(Double(row[19])) * scale * reference / (reference + rolloff * (clamped - reference))
        }
        let entity = try OpenALReplay.integer(row[3])
        if row[5] == "1", replay.realLoops.contains(entity) { gain *= 90.0 / 127.0 }
        return PlacedSource(
            owner: .loop(entity), sound: SoundHandle(try replay.handle(row[2])), isRelative: isRelative,
            position: position, velocity: try OpenALReplay.required(row, at: 12), gain: gain)
    }

    /// Returns `true` if a port's sound is placed as expected; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - source: The port's sound.
    ///   - expected: The placement worked out from ioquake3's row.
    /// - Returns: Whether the relative flag, position, velocity and gain agree within the tolerances.
    static func agrees(_ source: PlacedSource, _ expected: PlacedSource) -> Bool {
        source.isRelative == expected.isRelative
            && simd_distance(source.position, expected.position) <= OpenALPlacementTests.positionTolerance
            && simd_distance(source.velocity, expected.velocity) <= OpenALPlacementTests.positionTolerance
            && abs(source.gain - expected.gain) <= OpenALPlacementTests.gainTolerance
    }
}
