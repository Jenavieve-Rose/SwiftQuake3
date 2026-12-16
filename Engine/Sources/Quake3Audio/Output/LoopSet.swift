// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/snd_dma.c` (`S_AddLoopSounds`, `S_AddLoopingSound`).
// The spatial Doppler shift follows the OpenAL formula that ioquake3's backend relied on, with its two constants
// (design doc D-12); no ioquake3 or OpenAL code is used.
public import Quake3Foundation

/// An entity's looping sound as declared for one frame, which the output keeps playing while it stays declared.
///
/// The director makes one for each active loop when it makes a frame (``SoundDirector/makeFrame()``). id
/// merged the loops that share a sound into one stereo channel; PHASE places each entity's loop at the entity
/// instead, so a loop here is an entity's own.
///
/// ```swift
/// let loop = DeclaredLoop(entity: 22, sound: hum, origin: origin, velocity: .zero, isReal: true, classicRate: 1)
/// loop.gain  // 90/127: real loops play quieter
/// ```
public struct DeclaredLoop: Equatable, Sendable {
    /// The entity whose loop this is.
    public var entity: Int32

    /// The looping sound.
    public var sound: SoundHandle

    /// Where the entity is, in Quake units.
    public var origin: Vector3

    /// How fast the entity moves, in units a second.
    public var velocity: Vector3

    /// A Boolean value that indicates whether the loop plays until stopped (`S_AddRealLoopingSound`) rather than for
    /// the frame it is declared in.
    public var isReal: Bool

    /// The rate id's mixer would play the loop at for Doppler: its Doppler scale when Doppler is on for it,
    /// otherwise 1 (`snd_mix.c`).
    public var classicRate: Double

    /// The loop's volume before distance, 0 to 1: id's master volume of 127 for a frame's loop, 90 for a real one,
    /// over the 127 of an ordinary sound (`S_AddLoopSounds`).
    public var gain: Double { isReal ? 90.0 / 127.0 : 1 }

    /// Creates a declared loop.
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - sound: The sound.
    ///   - origin: Where the entity is.
    ///   - velocity: How fast it moves, in units a second.
    ///   - isReal: Whether it plays until stopped.
    ///   - classicRate: id's Doppler rate for it.
    public init(
        entity: Int32, sound: SoundHandle, origin: Vector3, velocity: Vector3, isReal: Bool, classicRate: Double
    ) {
        self.entity = entity
        self.sound = sound
        self.origin = origin
        self.velocity = velocity
        self.isReal = isReal
        self.classicRate = classicRate
    }
}

/// What changed in the declared loops from one frame to the next: the loops to start, the entities whose loops
/// stop, and the loops that keep playing with a new place or speed.
///
/// An entity's loop is the same loop while the entity keeps declaring the same sound; a new sound for the entity
/// stops the old loop and starts the new one.
///
/// ```swift
/// let change = LoopChange(from: playing, to: frame.loops)
/// for entity in change.stopped { stopLoop(entity) }
/// for loop in change.started { startLoop(loop) }
/// ```
public struct LoopChange: Equatable, Sendable {
    /// The loops that start this frame, by entity number.
    public var started: [DeclaredLoop] = []

    /// The entities whose loops stop this frame, in increasing order.
    public var stopped: [Int32] = []

    /// The loops that carry on, with this frame's place and speed, by entity number.
    public var continued: [DeclaredLoop] = []

    /// Creates the change from the loops playing to the loops declared.
    ///
    /// - Parameters:
    ///   - playing: The sound of each entity's playing loop.
    ///   - declared: The loops declared this frame, one for each entity at most.
    public init(from playing: [Int32: SoundHandle], to declared: [DeclaredLoop]) {
        var kept: Set<Int32> = []
        for loop in declared.sorted(by: { $0.entity < $1.entity }) {
            if playing[loop.entity] == loop.sound {
                continued.append(loop)
                kept.insert(loop.entity)
            } else {
                started.append(loop)
            }
        }
        stopped = playing.keys.filter { !kept.contains($0) }.sorted()
    }
}

/// The rate a moving loop plays at, as heard by a listener at rest.
public enum DopplerShift {
    /// OpenAL's Doppler factor as ioquake3 set it, `s_alDopplerFactor` (D-12).
    public static let openALDopplerFactor = 1.0

    /// OpenAL's speed of sound as ioquake3 set it, `s_alDopplerSpeed`, in Quake units a second (D-12).
    public static let openALSpeedOfSound = 9000.0

    /// Returns the rate OpenAL would play a source at: `c / (c − f·v)`, where `v` is the source's speed towards
    /// the listener, which ioquake3 always kept still.
    ///
    /// The speed towards the listener is kept below the speed of sound over the factor, as OpenAL requires, so the
    /// rate stays finite.
    ///
    /// ```swift
    /// DopplerShift.openALRate(source: .zero, velocity: Vector3(900, 0, 0), listener: Vector3(1000, 0, 0))  // 1.11
    /// ```
    ///
    /// - Parameters:
    ///   - source: Where the source is, in Quake units.
    ///   - velocity: How fast it moves, in units a second.
    ///   - listener: Where the listener is.
    /// - Returns: The playback rate, 1 for no shift.
    public static func openALRate(source: Vector3, velocity: Vector3, listener: Vector3) -> Double {
        let toListener = listener - source
        let distance = Double((toListener * toListener).sum().squareRoot())
        guard distance > 0 else { return 1 }
        let towards = Double((toListener * velocity).sum()) / distance
        let limit = openALSpeedOfSound / openALDopplerFactor
        let speed = min(towards, limit * 0.999)
        return openALSpeedOfSound / (openALSpeedOfSound - openALDopplerFactor * speed)
    }
}

extension SoundDirector {
    /// Returns the loops active now, each with id's Doppler rate, in entity order.
    ///
    /// - Returns: The declared loops; none while the sound system is stopped or muted.
    func declaredLoops() -> [DeclaredLoop] {
        guard isStarted, !isMuted else { return [] }
        return loops.indices.compactMap { index in
            let loop = loops[index]
            guard loop.isActive, let sound = loop.sound else { return nil }
            let rate = loop.isDoppler ? Double(loop.dopplerScale) : 1
            return DeclaredLoop(
                entity: Int32(index), sound: sound, origin: loop.origin, velocity: loop.velocity,
                isReal: !loop.isKilledByClearing, classicRate: rate)
        }
    }
}
