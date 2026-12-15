// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A type that plays what the client and its modules ask for: the calls of id's sound system (`snd_public.h`).
///
/// The client reaches its sound only through this protocol (audit A8.3). The PHASE output of Phase 12 conforms to
/// it, and ``RecordingSoundSystem`` writes each call down instead, for the tests and for headless runs. A sound is a
/// handle from ``register(_:isCompressed:)``; an entity is a number from 0 to 1,023, and a channel one of id's
/// `CHAN_` numbers.
///
/// ```swift
/// let menuSound = sound.register("sound/misc/menu1.wav", isCompressed: false)
/// sound.startLocalSound(menuSound, channel: 6)
/// ```
public protocol SoundSystem: AnyObject {
    /// Starts the sound system (`S_Init`).
    func start()

    /// Stops the sound system (`S_Shutdown`).
    func shutdown()

    /// Plays a sound once (`S_StartSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - origin: Where it plays, or `nil` to follow the entity.
    ///   - entity: The entity it comes from.
    ///   - channel: The entity's channel, whose last sound it may replace.
    func startSound(_ sound: Int32, at origin: Vector3?, entity: Int32, channel: Int32)

    /// Plays a sound for the listener alone, with no place (`S_StartLocalSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - channel: The channel.
    func startLocalSound(_ sound: Int32, channel: Int32)

    /// Starts music: an introduction, then a loop (`S_StartBackgroundTrack`).
    ///
    /// - Parameters:
    ///   - introduction: The file played first.
    ///   - loop: The file played after it, over and over.
    func startBackgroundTrack(introduction: String, loop: String)

    /// Stops the music (`S_StopBackgroundTrack`).
    func stopBackgroundTrack()

    /// Plays samples the client made, such as a cinematic's (`S_RawSamples`).
    ///
    /// - Parameters:
    ///   - count: The number of samples.
    ///   - rate: Samples a second.
    ///   - width: Bytes a sample of one channel.
    ///   - channels: 1 or 2.
    ///   - data: The samples.
    ///   - volume: How loud, from 0 to 1.
    func playRawSamples(count: Int32, rate: Int32, width: Int32, channels: Int32, data: [UInt8], volume: Float)

    /// Stops every sound (`S_StopAllSounds`).
    func stopAllSounds()

    /// Stops the looping sounds before the next frame adds them again (`S_ClearLoopingSounds`).
    ///
    /// - Parameter isKillingAll: Whether the loops stop at once instead of at the next update.
    func clearLoopingSounds(killingAll isKillingAll: Bool)

    /// Plays a sound in a loop from an entity for this frame (`S_AddLoopingSound`, `S_AddRealLoopingSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - entity: The entity.
    ///   - origin: Where it is.
    ///   - velocity: How fast it moves, for Doppler.
    ///   - isReal: Whether it keeps playing until stopped instead of for one frame.
    func addLoopingSound(_ sound: Int32, entity: Int32, origin: Vector3, velocity: Vector3, isReal: Bool)

    /// Stops an entity's looping sound (`S_StopLoopingSound`).
    ///
    /// - Parameter entity: The entity.
    func stopLoopingSound(entity: Int32)

    /// Moves the listener (`S_Respatialize`).
    ///
    /// - Parameters:
    ///   - entity: The entity the listener is.
    ///   - origin: Where it is.
    ///   - axis: Which way it faces.
    ///   - isUnderwater: Whether it is under water.
    func respatialize(entity: Int32, origin: Vector3, axis: Axis, isUnderwater: Bool)

    /// Moves an entity whose sounds follow it (`S_UpdateEntityPosition`).
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - origin: Where it is.
    func updateEntityPosition(entity: Int32, origin: Vector3)

    /// Mixes what the last frame asked for (`S_Update`).
    func update()

    /// Silences sound until it is started again (`S_DisableSounds`).
    func disable()

    /// Empties what is waiting to be heard (`S_ClearSoundBuffer`).
    func clearBuffer()

    /// Starts registering a level's sounds (`S_BeginRegistration`).
    func beginRegistration()

    /// Returns a sound's handle, or 0 for one that can't be found (`S_RegisterSound`).
    ///
    /// - Parameters:
    ///   - name: The sound's path.
    ///   - isCompressed: Whether it may be kept compressed.
    /// - Returns: The handle.
    /// - Throws: `EngineError.fatal` for an empty name, as id's registry stops.
    func register(_ name: String, isCompressed: Bool) throws(EngineError) -> Int32

    /// Takes what the sound system printed since the last time.
    ///
    /// - Returns: The text.
    func takeOutput() -> String
}
