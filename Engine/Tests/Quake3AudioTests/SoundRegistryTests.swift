// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Audio

/// T12.1: the sound registry's numbering, missing and damaged files, and the 4,096 limit (`snd_dma.c`).
@Suite("T12.1: sound registry")
struct SoundRegistryTests {
    /// Returns a RIFF file of plain samples.
    ///
    /// - Parameters:
    ///   - rate: The samples of each channel in a second.
    ///   - channels: The channels.
    ///   - width: The bytes of each sample.
    ///   - frames: The samples of each channel.
    /// - Returns: The file's bytes, each sample 0.
    static func wave(rate: Int = 22050, channels: Int = 1, width: Int = 2, frames: Int = 100) -> [UInt8] {
        func little(_ value: Int, _ count: Int) -> [UInt8] {
            (0..<count).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        }
        let data = frames * channels * width
        return Array("RIFF".utf8) + little(36 + data, 4) + Array("WAVEfmt ".utf8) + little(16, 4) + little(1, 2)
            + little(channels, 2) + little(rate, 4) + little(rate * channels * width, 4) + little(channels * width, 2)
            + little(width * 8, 2) + Array("data".utf8) + little(data, 4)
            + [UInt8](repeating: width == 1 ? 128 : 0, count: data)
    }

    /// Returns a registry over files held in memory.
    ///
    /// - Parameter files: The files by path.
    /// - Returns: The registry, nothing registered yet.
    static func registry(_ files: [String: [UInt8]]) -> SoundRegistry {
        SoundRegistry(read: { path in files[path] })
    }

    /// The files most tests register: the hit sound and two effects.
    static let files: [String: [UInt8]] = [
        "sound/feedback/hit.wav": wave(), "sound/misc/menu1.wav": wave(rate: 11025, frames: 441),
        "sound/misc/menu2.wav": wave(rate: 44100, frames: 4410), "sound/misc/stereo.wav": wave(channels: 2),
        "sound/misc/eight.wav": wave(width: 1), "sound/misc/broken.wav": Array("RIFFxxxxJUNK".utf8),
    ]

    @Test("The hit sound is 0, names keep their numbers whatever their case, and lengths are counted at 22,050 Hz")
    func numbering() throws {
        var registry = Self.registry(Self.files)
        try registry.beginRegistration()
        try registry.beginRegistration()
        #expect(registry.sounds.map(\.name) == ["sound/feedback/hit.wav"])
        #expect(try registry.register("sound/misc/menu1.wav") == SoundHandle(1))
        #expect(try registry.register("sound/misc/menu2.wav") == SoundHandle(2))
        #expect(try registry.register("SOUND/MISC/Menu1.wav") == SoundHandle(1))
        #expect(registry.sounds.count == 3)
        #expect(registry[SoundHandle(1)].mixerLength == 882)
        #expect(registry[SoundHandle(2)].mixerLength == 2205)
        #expect(registry.takePendingSounds() == [SoundHandle(0), SoundHandle(1), SoundHandle(2)])
        #expect(registry.takePendingSounds().isEmpty)
        #expect(
            registry.takeNotices().map(\.text) == [
                "^3WARNING: sound/misc/menu1.wav is not a 22kHz wav file\n",
                "^3WARNING: sound/misc/menu2.wav is not a 22kHz wav file\n",
            ])
    }

    @Test("Missing, damaged, stereo and player sounds keep a number, play the default ramp and answer 0")
    func missingSounds() throws {
        var registry = Self.registry(Self.files)
        try registry.beginRegistration()
        for name in ["sound/misc/gone.wav", "sound/misc/stereo.wav", "sound/misc/broken.wav", "*death1.wav"] {
            #expect(try registry.register(name) == SoundHandle(0))
            #expect(try registry.register(name) == SoundHandle(0))
        }
        #expect(registry.sounds.count == 5)
        #expect(registry.sounds.dropFirst().allSatisfy { $0.isDefault && $0.sample == SoundRegistry.defaultSample })
        #expect(registry[SoundHandle(1)].mixerLength == 512)
        #expect(SoundRegistry.defaultSample.samples == (0..<512).map { Int16($0) })
        let notices = registry.takeNotices().map(\.text)
        #expect(notices.count(where: { $0 == "^3WARNING: could not find sound/misc/gone.wav - using default\n" }) == 2)
        #expect(notices.contains("sound/misc/stereo.wav is a stereo wav file\n"))
        #expect(notices.contains("sound/misc/broken.wav is a stereo wav file\n"))
        #expect(notices.contains("^3WARNING: could not find *death1.wav - using default\n"))
    }

    @Test("An 8-bit sound loads, widened, with a developer warning")
    func eightBitSound() throws {
        var registry = Self.registry(Self.files)
        #expect(try registry.register("sound/misc/eight.wav") == SoundHandle(0))
        #expect(!registry[SoundHandle(0)].isDefault)
        #expect(registry[SoundHandle(0)].sample.samples.allSatisfy { $0 == 0 })
        let notices = registry.takeNotices()
        #expect(notices.map(\.text) == ["^3WARNING: sound/misc/eight.wav is a 8 bit wav file\n"])
        #expect(notices.allSatisfy { $0.isForDevelopers })
    }

    @Test("A long name answers 0 without a number, an empty one stops the engine, and so does sound 4,097")
    func limits() throws {
        var registry = Self.registry([:])
        #expect(try registry.register(String(repeating: "a", count: 64)) == SoundHandle(0))
        #expect(registry.sounds.isEmpty)
        #expect(registry.takeNotices().map(\.text) == ["Sound name exceeds MAX_QPATH\n"])
        #expect(throws: EngineError.fatal("S_FindName: empty name\n")) { try registry.register("") }
        for index in 0..<SoundRegistry.capacity { _ = try registry.register("s\(index)") }
        #expect(registry.sounds.count == 4096)
        #expect(try registry.register("S4095") == SoundHandle(0))
        #expect(throws: EngineError.fatal("S_FindName: out of sfx_t")) { try registry.register("one more") }
    }

    @Test(
        "Every sound in the retail archives' sound folder loads", .tags(.retailData),
        .enabled(if: RetailData.isAvailable, "Needs the retail data"))
    func retailSounds() throws {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        var registry = SoundRegistry(read: { path throws(MalformedDataError) in try files.contents(of: path) })
        try registry.beginRegistration()
        let names = files.listFiles(matching: "sound/*.wav")
        for name in names { _ = try registry.register(name) }
        let defaults = registry.sounds.filter(\.isDefault).map(\.name)
        #expect(names.count > 500)
        #expect(defaults.isEmpty, "defaults: \(defaults)")
    }
}
