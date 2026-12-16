// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/snd_dma.c`.

import Quake3Commands
public import Quake3Foundation

extension SoundDirector {
    /// The distance within which a sound plays at full volume, in world units (`SOUND_FULLVOLUME`).
    public static let fullVolumeDistance: Float = 80

    /// The volume lost for each unit beyond ``fullVolumeDistance`` (`SOUND_ATTENUATE`).
    public static let attenuation: Float = 0.0008

    /// Moves the listener and works out every playing channel's volumes, then merges the frame's loops into the loop
    /// channels (`S_Respatialize`).
    ///
    /// - Parameters:
    ///   - entity: The entity the listener is.
    ///   - head: Where the listener's head is.
    ///   - axis: Which way the listener faces.
    ///   - time: The engine's clock, recorded as each looping sound's last use.
    public mutating func respatialize(entity: Int32, head: Vector3, axis: Axis, milliseconds time: Int32) {
        guard isStarted, !isMuted else { return }
        listenerEntity = entity
        listenerOrigin = head
        listenerAxis = axis
        for index in channels.indices where channels[index].sound != nil {
            // Anything from the view entity is always at full volume.
            if channels[index].entity == listenerEntity {
                channels[index].leftVolume = channels[index].masterVolume
                channels[index].rightVolume = channels[index].masterVolume
                continue
            }
            let origin = channels[index].hasFixedOrigin ? channels[index].origin : position(of: channels[index].entity)
            (channels[index].leftVolume, channels[index].rightVolume) = spatialize(
                origin, masterVolume: channels[index].masterVolume)
        }
        addLoopSounds(milliseconds: time)
    }

    /// Records where an entity is, for the sounds that follow it (`S_UpdateEntityPosition`).
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - origin: Where it is.
    /// - Throws: `EngineError.drop` for an entity out of range.
    public mutating func updateEntityPosition(_ entity: Int32, origin: Vector3) throws(EngineError) {
        guard (0..<Int32(Self.entityCount)).contains(entity) else {
            throw .drop("S_UpdateEntityPosition: bad entitynum \(entity)")
        }
        loops[Int(entity)].origin = origin
    }

    /// Declares an entity's looping sound for this frame, with Doppler worked out from its speed
    /// (`S_AddLoopingSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's number.
    ///   - entity: The entity.
    ///   - origin: Where it is.
    ///   - velocity: How fast it moves, in units a second.
    ///   - frame: The client's frame count (`cls.framecount`).
    ///   - registry: The sounds.
    public mutating func addLoopingSound(
        _ sound: SoundHandle, entity: Int32, origin: Vector3, velocity: Vector3, frame: Int32, registry: SoundRegistry
    ) {
        guard isStarted, !isMuted else { return }
        guard registry.contains(sound) else { return notices.append(ConsoleNotice("^3")) }
        guard loops.indices.contains(Int(entity)) else { return }
        let index = Int(entity)
        loops[index].origin = origin
        loops[index].velocity = velocity
        loops[index].isActive = true
        loops[index].isKilledByClearing = true
        loops[index].isDoppler = false
        loops[index].oldDopplerScale = 1
        loops[index].dopplerScale = 1
        loops[index].sound = sound
        if isDopplerEnabled, Self.squaredLength(velocity) > 0 {
            loops[index].isDoppler = true
            let listener = position(of: listenerEntity)
            let before = Self.squaredLength(listener - origin)
            let after = Self.squaredLength(listener - (origin + velocity))
            loops[index].oldDopplerScale = loops[index].frameNumber &+ 1 != frame ? 1 : loops[index].dopplerScale
            loops[index].dopplerScale = after / (before * 100)
            // Don't bother with the maths.
            if loops[index].dopplerScale <= 1 { loops[index].isDoppler = false }
        }
        loops[index].frameNumber = frame
    }

    /// Declares an entity's looping sound that plays until it is stopped, without Doppler
    /// (`S_AddRealLoopingSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's number.
    ///   - entity: The entity.
    ///   - origin: Where it is.
    ///   - velocity: How fast it moves.
    ///   - registry: The sounds.
    public mutating func addRealLoopingSound(
        _ sound: SoundHandle, entity: Int32, origin: Vector3, velocity: Vector3, registry: SoundRegistry
    ) {
        guard isStarted, !isMuted else { return }
        guard registry.contains(sound) else { return notices.append(ConsoleNotice("^3")) }
        guard loops.indices.contains(Int(entity)) else { return }
        let index = Int(entity)
        loops[index].origin = origin
        loops[index].velocity = velocity
        loops[index].sound = sound
        loops[index].isActive = true
        loops[index].isKilledByClearing = false
        loops[index].isDoppler = false
    }

    /// Stops an entity's looping sound (`S_StopLoopingSound`).
    ///
    /// - Parameter entity: The entity.
    public mutating func stopLoopingSound(entity: Int32) {
        guard loops.indices.contains(Int(entity)) else { return }
        loops[Int(entity)].isActive = false
        loops[Int(entity)].isKilledByClearing = false
    }

    /// Returns a vector's squared length, summed left to right in single precision (`VectorLengthSquared`,
    /// `DistanceSquared`, `q_math.c`).
    ///
    /// - Parameter vector: The vector.
    /// - Returns: x² + y² + z².
    static func squaredLength(_ vector: Vector3) -> Float {
        vector.x * vector.x + vector.y * vector.y + vector.z * vector.z
    }

    /// Returns where an entity is, for a sound that follows it; the origin for an entity out of range, whose
    /// position id read from past the end of its table.
    ///
    /// - Parameter entity: The entity.
    /// - Returns: Its last position.
    func position(of entity: Int32) -> Vector3 {
        loops.indices.contains(Int(entity)) ? loops[Int(entity)].origin : .zero
    }

    /// Stops the frame's ordinary loops, or every loop (`S_ClearLoopingSounds`).
    ///
    /// - Parameter isKillingAll: Whether real loops stop too.
    public mutating func clearLoopingSounds(killingAll isKillingAll: Bool) {
        for index in loops.indices where isKillingAll || loops[index].isKilledByClearing {
            stopLoopingSound(entity: Int32(index))
        }
        loopChannelCount = 0
    }

    /// Spatialises the active loops and merges those that share a sound into loop channels (`S_AddLoopSounds`).
    ///
    /// - Parameter time: The engine's clock.
    mutating func addLoopSounds(milliseconds time: Int32) {
        loopChannelCount = 0
        loopFrame &+= 1
        for index in loops.indices {
            let loop = loops[index]
            guard loop.isActive, loop.mergeFrame != loopFrame, let sound = loop.sound else { continue }
            var (leftTotal, rightTotal) = spatialize(loop.origin, masterVolume: loop.isKilledByClearing ? 127 : 90)
            lastTimesUsed[sound] = time
            for other in (index + 1)..<loops.count {
                guard loops[other].isActive, !loops[other].isDoppler, loops[other].sound == sound else { continue }
                loops[other].mergeFrame = loopFrame
                let (left, right) = spatialize(
                    loops[other].origin, masterVolume: loops[other].isKilledByClearing ? 127 : 90)
                leftTotal &+= left
                rightTotal &+= right
            }
            // Not audible.
            if leftTotal == 0 && rightTotal == 0 { continue }
            loopChannels[loopChannelCount].masterVolume = 127
            loopChannels[loopChannelCount].leftVolume = min(leftTotal, 255)
            loopChannels[loopChannelCount].rightVolume = min(rightTotal, 255)
            loopChannels[loopChannelCount].sound = sound
            loopChannels[loopChannelCount].isDoppler = loop.isDoppler
            loopChannels[loopChannelCount].dopplerScale = loop.dopplerScale
            loopChannels[loopChannelCount].oldDopplerScale = loop.oldDopplerScale
            loopChannelCount += 1
            if loopChannelCount == Self.channelCount { return }
        }
    }

    /// Returns the volumes on each side of a sound at a point: full within 80 units, then fading by 0.0008 a unit,
    /// panned by which side of the listener it is on (`S_SpatializeOrigin`).
    ///
    /// - Parameters:
    ///   - origin: Where the sound is.
    ///   - masterVolume: Its volume before spatialisation, 0 to 255.
    /// - Returns: The left and right volumes, 0 to 255.
    func spatialize(_ origin: Vector3, masterVolume: Int32) -> (left: Int32, right: Int32) {
        var source = origin - listenerOrigin
        var distance = source.normalize() - Self.fullVolumeDistance
        // Close enough to be at full volume.
        if distance < 0 { distance = 0 }
        distance *= Self.attenuation
        let rotated = listenerAxis.components(of: source)
        let dot = -rotated.y
        var rightScale: Float = 1
        var leftScale: Float = 1
        // No spatialisation for one channel.
        if outputChannels != 1 {
            rightScale = max(Float(0.5 * (1.0 + Double(dot))), 0)
            leftScale = max(Float(0.5 * (1.0 - Double(dot))), 0)
        }
        // vec_t scale = (1.0 - dist) * rscale, in double, then the int volume truncates.
        let right = Float(masterVolume) * Float((1.0 - Double(distance)) * Double(rightScale))
        let left = Float(masterVolume) * Float((1.0 - Double(distance)) * Double(leftScale))
        return (max(Int32(left), 0), max(Int32(right), 0))
    }
}
