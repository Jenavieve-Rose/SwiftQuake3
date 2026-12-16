// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/snd_dma.c` and `snd_mem.c`.

public import Quake3Assets
public import Quake3Commands
public import Quake3Foundation

/// A registered sound's number, as the game modules and the client pass it (`sfxHandle_t`).
///
/// Numbers count from 0 in the order sounds were first registered; `sound/feedback/hit.wav` is always 0. A sound
/// whose file couldn't be loaded keeps its number but registration answers 0 for it, so the game plays the hit
/// sound in its place.
///
/// ```swift
/// let handle = try registry.register("sound/misc/menu1.wav")
/// let sound = registry[handle]
/// ```
public struct SoundHandle: Hashable, Comparable, Sendable {
    /// The number, an index into the registry.
    public let rawValue: Int32

    /// Creates a handle from a number the game passed.
    ///
    /// - Parameter rawValue: The number.
    public init(_ rawValue: Int32) { self.rawValue = rawValue }

    /// Returns `true` if `lhs` was registered before `rhs`; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - lhs: A handle.
    ///   - rhs: Another handle.
    /// - Returns: Whether `lhs`'s number is the smaller.
    public static func < (lhs: SoundHandle, rhs: SoundHandle) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A sound the registry holds: its name and its samples, or the default sound in place of a file it couldn't load.
public struct RegisteredSound: Sendable {
    /// The name it was registered by, as first given.
    public let name: String

    /// The samples: the file's, or the default sound's ramp.
    public let sample: SoundSample

    /// A Boolean value that indicates whether the file couldn't be loaded and the default sound stands in
    /// (`defaultSound`).
    public let isDefault: Bool

    /// The sound's length in samples at the mixer's rate, as `ResampleSfx` worked it out (`soundLength`).
    ///
    /// id resampled every sound to the mixer's 22,050 Hz on load; the port keeps the file's rate and plays it
    /// through the audio engine, but the start-sound rules time channels by this length.
    public var mixerLength: Int {
        if isDefault { return sample.frameCount }
        // stepscale = (float)inrate / dma.speed; outcount = sfx->soundLength / stepscale.
        let step = Float(sample.sampleRate) / Float(SoundRegistry.mixerRate)
        return Int(Float(sample.frameCount) / step)
    }
}

/// The game's sounds, named and numbered as id's registry numbered them (`s_knownSfx`, `S_FindName`).
///
/// A sound is registered once by name, compared case aside, and keeps its number for the registry's whole life,
/// across map changes and `snd_restart`, as in 1.32b. Its file is read and decoded when it is first registered; a
/// file that is missing, damaged or stereo gives the default sound (`S_DefaultSound`), a 512-sample ramp, and
/// registration answers 0 with id's warning. The registry holds at most 4,096 sounds (`MAX_SFX`); one more stops the
/// engine. Newly loaded sounds wait in ``pendingSounds`` until the audio output takes them, so decoding is the only
/// work registration does on the game's thread.
///
/// ```swift
/// var registry = SoundRegistry(read: { try files.contents(of: $0) })
/// try registry.beginRegistration()
/// let handle = try registry.register("sound/misc/menu1.wav")  // 1
/// let notices = registry.takeNotices()
/// ```
public struct SoundRegistry: Sendable {
    /// The most sounds the registry holds (`MAX_SFX`).
    public static let capacity = 4096

    /// The rate in hertz of id's mixer on the Mac, which sounds' lengths are counted in (`dma.speed`,
    /// `macosx_snddma.m`).
    public static let mixerRate = 22050

    /// The sound registered first into an empty registry, whose number 0 every missing sound answers
    /// (`S_BeginRegistration`).
    public static let hitSoundName = "sound/feedback/hit.wav"

    /// The sound played in place of one that couldn't be loaded: 512 samples rising from 0 to 511
    /// (`S_DefaultSound`).
    public static let defaultSample = SoundSample(
        sampleRate: mixerRate, channelCount: 1, samples: (0..<512).map { Int16($0) })

    /// Reads a file's bytes, or returns `nil` when there is no such file.
    private let read: @Sendable (String) throws(MalformedDataError) -> [UInt8]?

    /// The sounds in number order.
    public private(set) var sounds: [RegisteredSound] = []

    /// Each sound's number by its name with ASCII letters lowered, standing in for id's hash chains
    /// (`sfxHash`, `S_HashSFXName`).
    private var numbers: [String: Int] = [:]

    /// The numbers of the sounds loaded since the audio output last took them, in the order they were loaded.
    public private(set) var pendingSounds: [SoundHandle] = []

    /// What registration printed since the notices were last taken.
    private var notices: [ConsoleNotice] = []

    /// Creates an empty registry.
    ///
    /// - Parameter read: Returns a file's bytes, or `nil` when there is no such file; it throws when an archive
    ///   holding the file is damaged.
    public init(read: @escaping @Sendable (String) throws(MalformedDataError) -> [UInt8]?) {
        self.read = read
    }

    /// Accesses a registered sound.
    ///
    /// - Parameter handle: The sound's number; it must be one the registry gave.
    public subscript(handle: SoundHandle) -> RegisteredSound { sounds[Int(handle.rawValue)] }

    /// Returns `true` if `handle` names a registered sound; otherwise, `false`.
    ///
    /// The start-sound calls check this first and refuse a bad number with a warning, as id's did.
    ///
    /// - Parameter handle: The number the game passed.
    /// - Returns: Whether it is in range.
    public func contains(_ handle: SoundHandle) -> Bool { sounds.indices.contains(Int(handle.rawValue)) }

    /// Registers the hit sound into an empty registry, so it is number 0 (`S_BeginRegistration`).
    ///
    /// - Throws: `EngineError.fatal` only if the registry were full, which an empty one never is.
    public mutating func beginRegistration() throws(EngineError) {
        if sounds.isEmpty { _ = try register(Self.hitSoundName) }
    }

    /// Registers a sound by name and returns its number, loading its file the first time (`S_RegisterSound`).
    ///
    /// - Parameter name: The sound's path, such as `sound/weapons/rocket/rocklf1a.wav`. A name starting with `*`
    ///   is a player's sound, which is never loaded directly.
    /// - Returns: The sound's number; 0 for a name of 64 bytes or more, and for a sound whose file couldn't be
    ///   loaded.
    /// - Throws: `EngineError.fatal` for an empty name, or when 4,096 sounds are registered already.
    public mutating func register(_ name: String) throws(EngineError) -> SoundHandle {
        guard name.gameBytes.count < GamePath.maximumLength else {
            notices.append(ConsoleNotice("Sound name exceeds MAX_QPATH\n"))
            return SoundHandle(0)
        }
        let index: Int
        let key = name.lowercasedASCII
        if let found = numbers[key] {
            index = found
        } else {
            guard !name.isEmpty else { throw .fatal("S_FindName: empty name\n") }
            guard sounds.count < Self.capacity else { throw .fatal("S_FindName: out of sfx_t") }
            sounds.append(load(name))
            index = sounds.count - 1
            numbers[key] = index
            pendingSounds.append(SoundHandle(Int32(index)))
        }
        guard !sounds[index].isDefault else {
            notices.append(ConsoleNotice("^3WARNING: could not find \(sounds[index].name) - using default\n"))
            return SoundHandle(0)
        }
        return SoundHandle(Int32(index))
    }

    /// Returns the sounds loaded since the last call, and forgets them.
    ///
    /// The audio output registers each with its engine; after a restart it registers ``sounds`` whole instead.
    ///
    /// - Returns: Their numbers, in the order they were loaded.
    public mutating func takePendingSounds() -> [SoundHandle] {
        defer { pendingSounds.removeAll() }
        return pendingSounds
    }

    /// Returns what registration printed since the last call, and forgets it.
    ///
    /// - Returns: The console lines, in order.
    public mutating func takeNotices() -> [ConsoleNotice] {
        defer { notices.removeAll() }
        return notices
    }

    /// Reads and decodes a sound's file, or gives the default sound when it can't (`S_memoryLoad`, `S_LoadSound`).
    ///
    /// - Parameter name: The sound's path.
    /// - Returns: The sound.
    private mutating func load(_ name: String) -> RegisteredSound {
        let missing = RegisteredSound(name: name, sample: Self.defaultSample, isDefault: true)
        // Player sounds are never loaded directly.
        guard !name.hasPrefix("*"), let contents = try? read(name), !contents.isEmpty else { return missing }
        let sample: SoundSample
        do {
            sample = try SoundSample(contents: contents, file: name)
        } catch {
            // GetWavinfo prints why and leaves the channel count 0, which S_LoadSound reports as stereo.
            notices.append(ConsoleNotice(error.reason + "\n"))
            notices.append(ConsoleNotice("\(name) is a stereo wav file\n"))
            return missing
        }
        guard sample.channelCount == 1 else {
            notices.append(ConsoleNotice("\(name) is a stereo wav file\n"))
            return missing
        }
        if sample.fileSampleWidth == 1 {
            notices.append(ConsoleNotice("^3WARNING: \(name) is a 8 bit wav file\n", isForDevelopers: true))
        }
        if sample.sampleRate != Self.mixerRate {
            notices.append(
                ConsoleNotice("^3WARNING: \(name) is not a 22kHz wav file\n", isForDevelopers: true))
        }
        return RegisteredSound(name: name, sample: sample, isDefault: false)
    }
}
