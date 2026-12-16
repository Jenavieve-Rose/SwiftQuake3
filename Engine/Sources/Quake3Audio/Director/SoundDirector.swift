// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/snd_dma.c`.

public import Quake3Commands
public import Quake3Foundation

/// The rules of id's sound mixer without the mixing: which sound takes which channel, when it is replaced, when its
/// channel is free again, and how loud each side hears it (`snd_dma.c`).
///
/// The client calls the director as id's client called `S_StartSound`, `S_Respatialize`, `S_AddLoopingSound` and
/// `S_Update`; the director keeps id's 96 channels, its free list, its loop table and its mixer clock, and emits
/// ``AudioCommand`` values that the audio output carries out. Every input that id read from a clock or a device is
/// a parameter here: the engine's milliseconds, the client's frame count and the sound card's position. So the
/// same calls give the same decisions as id's code, which T12.2 checks against `snd_dma.c` itself.
///
/// Two of id's loops read past the 96 playing channels: the double-start check reads every second channel and
/// goes on into the loop channels, and the last stealing loop starts after the end. In id's build the loop
/// channels came next in memory (`s_channels`, then `loop_channels`), so ``slot(_:)`` reads them, as id did.
///
/// ```swift
/// var director = SoundDirector()
/// director.start()
/// director.startSound(SoundHandle(3), at: nil, entity: 5, channel: 2, milliseconds: 1_000, registry: registry)
/// director.update(dmaPosition: 8_192, registry: registry)
/// let commands = director.takeCommands()
/// ```
public struct SoundDirector: Sendable {
    /// The playing channels (`MAX_CHANNELS`).
    public static let channelCount = 96

    /// The entities a looping sound or a following sound can belong to (`MAX_GENTITIES`).
    public static let entityCount = 1024

    /// The marker for a channel whose start sample the next mix sets (`START_SAMPLE_IMMEDIATE`).
    public static let startImmediately: Int32 = 0x7fff_ffff

    /// The announcer's entity channel, which stealing never takes (`CHAN_ANNOUNCER`).
    public static let announcerChannel: Int32 = 7

    /// The playing channels, in id's order.
    public internal(set) var channels = [SoundChannel](repeating: SoundChannel(), count: channelCount)

    /// The loop channels the last loop pass filled; only the first ``loopChannelCount`` hold this frame's loops.
    public internal(set) var loopChannels = [SoundChannel](repeating: SoundChannel(), count: channelCount)

    /// The loop channels this frame uses (`numLoopChannels`).
    public internal(set) var loopChannelCount = 0

    /// Each entity's looping sound and position (`loopSounds`).
    public internal(set) var loops = [LoopingSound](repeating: LoopingSound(), count: entityCount)

    /// The free playing channels, the next one to take last (id's linked `freelist`).
    var freeChannels: [Int] = []

    /// When each sound was last started or looped, in the engine's milliseconds (`lastTimeUsed`).
    var lastTimesUsed: [SoundHandle: Int32] = [:]

    /// The entity the listener is, whose sounds play at full volume (`listener_number`).
    public internal(set) var listenerEntity: Int32 = 0

    /// Where the listener's head is (`listener_origin`).
    public internal(set) var listenerOrigin = Vector3.zero

    /// Which way the listener faces (`listener_axis`).
    public internal(set) var listenerAxis = Axis.identity

    /// A Boolean value that indicates whether the sound system has started (`s_soundStarted`).
    public internal(set) var isStarted = false

    /// A Boolean value that indicates whether sounds are muted until the next registration (`s_soundMuted`).
    public internal(set) var isMuted = false

    /// A Boolean value that indicates whether moving loops change rate for Doppler (`s_doppler`).
    public var isDopplerEnabled = true

    /// The output's channels: 2 for stereo, 1 to hear both sides at once (`dma.channels`).
    public var outputChannels = 2

    /// The mixer clock: the sound card's position and what has been painted (`s_soundtime`, `s_paintedtime`).
    public internal(set) var clock = MixerClock()

    /// The loop passes made so far (`loopFrame`).
    var loopFrame: Int32 = 0

    /// The decisions made since the output last took them.
    var commands: [AudioCommand] = []

    /// What the director printed since the notices were last taken.
    var notices: [ConsoleNotice] = []

    /// Creates a director whose sound system hasn't started.
    public init() {}

    /// Starts the sound system with every channel free (`S_Init`, `S_ChannelSetup`).
    public mutating func start() {
        isStarted = true
        clearChannels()
    }

    /// Stops the sound system; until it starts again, every call is ignored (`S_Shutdown`).
    public mutating func shutdown() { isStarted = false }

    /// Lets sounds play again after a registration began (`S_BeginRegistration`).
    public mutating func beginRegistration() { isMuted = false }

    /// Stops every sound and mutes the system until the next registration (`S_DisableSounds`).
    public mutating func disable() {
        stopAllSounds()
        isMuted = true
    }

    /// Returns the decisions made since the last call, and forgets them.
    ///
    /// - Returns: The commands, in the order they were made.
    public mutating func takeCommands() -> [AudioCommand] {
        defer { commands.removeAll() }
        return commands
    }

    /// Returns what the director printed since the last call, and forgets it.
    ///
    /// - Returns: The console lines, in order.
    public mutating func takeNotices() -> [ConsoleNotice] {
        defer { notices.removeAll() }
        return notices
    }

    /// Returns the channel at a position in id's memory: the playing channels, then the loop channels.
    ///
    /// - Parameter index: The position, 0 to 191.
    /// - Returns: The channel there.
    func slot(_ index: Int) -> SoundChannel {
        index < Self.channelCount ? channels[index] : loopChannels[index - Self.channelCount]
    }

    /// Plays a sound from an entity or a point, taking a channel by id's rules (`S_StartSound`).
    ///
    /// The same sound on the same entity is not started twice within 50 milliseconds, nor more than 4 times at once
    /// (8 for the listener's own entity). With no channel free, the oldest channel of the same entity is taken, then
    /// the oldest of any other entity but the listener's, never the announcer's; with none of those, the sound is
    /// dropped.
    ///
    /// - Parameters:
    ///   - sound: The sound's number.
    ///   - origin: Where the sound plays, or `nil` to follow the entity.
    ///   - entity: The entity the sound belongs to.
    ///   - channel: The entity's channel, such as `CHAN_WEAPON`.
    ///   - time: The engine's clock (`Com_Milliseconds`).
    ///   - registry: The sounds, to check the number.
    /// - Throws: `EngineError.drop` for an entity out of range when the sound follows it.
    public mutating func startSound(
        _ sound: SoundHandle, at origin: Vector3?, entity: Int32, channel: Int32, milliseconds time: Int32,
        registry: SoundRegistry
    ) throws(EngineError) {
        guard isStarted, !isMuted else { return }
        if origin == nil, entity < 0 || entity > Int32(Self.entityCount) {
            throw .drop("S_StartSound: bad entitynum \(entity)")
        }
        guard registry.contains(sound) else {
            // id passes the colour as the format, so only the colour is printed.
            notices.append(ConsoleNotice("^3"))
            return
        }
        if isLimited(sound, entity: entity, milliseconds: time) { return }
        lastTimesUsed[sound] = time
        let number: Int
        let isReplacing: Bool
        if let free = freeChannels.popLast() {
            channels[free].allocationTime = time
            number = free
            isReplacing = false
        } else {
            guard let stolen = channelToSteal(for: entity, oldest: time) else {
                notices.append(ConsoleNotice("dropping sound\n"))
                return
            }
            channels[stolen].allocationTime = time
            number = stolen
            isReplacing = true
        }
        fill(number, with: sound, at: origin, entity: entity, channel: channel, isReplacing: isReplacing)
    }

    /// Returns `true` if id's limits on copies of a sound refuse another start; otherwise, `false`.
    ///
    /// The same sound on the same entity is refused within 50 milliseconds of a copy's start, and when more than 4
    /// copies play (8 for the listener's own entity).
    ///
    /// - Parameters:
    ///   - sound: The sound.
    ///   - entity: The entity it belongs to.
    ///   - time: The engine's clock in milliseconds.
    /// - Returns: Whether the start is refused.
    func isLimited(_ sound: SoundHandle, entity: Int32, milliseconds time: Int32) -> Bool {
        let allowed = entity == listenerEntity ? 8 : 4
        var playing = 0
        // id indexes ch[i] while also advancing ch, so it reads every second channel, past the end into the loop
        // channels.
        for index in 0..<Self.channelCount {
            let other = slot(2 * index)
            if other.entity == entity, other.sound == sound {
                if time &- other.allocationTime < 50 { return true }
                playing += 1
            }
        }
        return playing > allowed
    }

    /// Sets up a channel for a sound as `S_StartSound` does and tells the output.
    ///
    /// - Parameters:
    ///   - number: The channel's number.
    ///   - sound: The sound.
    ///   - origin: Where the sound plays, or `nil` to follow the entity.
    ///   - entity: The entity the sound belongs to.
    ///   - channel: The entity's channel.
    ///   - isReplacing: Whether the channel was taken from a playing sound, which then stops.
    mutating func fill(
        _ number: Int, with sound: SoundHandle, at origin: Vector3?, entity: Int32, channel: Int32, isReplacing: Bool
    ) {
        channels[number].hasFixedOrigin = origin != nil
        if let origin { channels[number].origin = origin }
        channels[number].masterVolume = 127
        channels[number].entity = entity
        channels[number].sound = sound
        channels[number].startSample = Self.startImmediately
        channels[number].entityChannel = channel
        channels[number].leftVolume = 127
        channels[number].rightVolume = 127
        channels[number].isDoppler = false
        // S_Respatialize gives the listener's own entity full volume whatever its origin; spatial mode places a fixed
        // one, as ioquake3 did, so the output is told which it is.
        let placement: SoundPlacement =
            if entity == listenerEntity {
                origin.map(SoundPlacement.listenerFixed) ?? .listener
            } else if let origin { .fixed(origin) } else { .entity(entity) }
        commands.append(
            isReplacing
                ? .replace(channel: number, sound: sound, placement: placement)
                : .start(channel: number, sound: sound, placement: placement))
    }

    /// Plays a sound at the listener, at full volume on both sides (`S_StartLocalSound`).
    ///
    /// - Parameters:
    ///   - sound: The sound's number.
    ///   - channel: The listener's channel for it.
    ///   - time: The engine's clock.
    ///   - registry: The sounds.
    /// - Throws: `EngineError.drop` never in practice: the listener's entity is always in range.
    public mutating func startLocalSound(
        _ sound: SoundHandle, channel: Int32, milliseconds time: Int32, registry: SoundRegistry
    ) throws(EngineError) {
        guard isStarted, !isMuted else { return }
        guard registry.contains(sound) else {
            notices.append(ConsoleNotice("^3"))
            return
        }
        try startSound(sound, at: nil, entity: listenerEntity, channel: channel, milliseconds: time, registry: registry)
    }

    /// Returns the channel `S_StartSound` takes when none is free, or `nil` to drop the sound.
    ///
    /// - Parameters:
    ///   - entity: The entity starting a sound.
    ///   - start: The starting sound's last use, the time to beat (`oldest`).
    /// - Returns: The channel's number.
    private func channelToSteal(for entity: Int32, oldest start: Int32) -> Int? {
        var oldest = start
        var chosen: Int?
        for (index, channel) in channels.enumerated()
        where channel.entity != listenerEntity && channel.entity == entity && channel.allocationTime < oldest
            && channel.entityChannel != Self.announcerChannel
        {
            oldest = channel.allocationTime
            chosen = index
        }
        if let chosen { return chosen }
        for (index, channel) in channels.enumerated()
        where channel.entity != listenerEntity && channel.allocationTime < oldest
            && channel.entityChannel != Self.announcerChannel
        {
            oldest = channel.allocationTime
            chosen = index
        }
        if let chosen { return chosen }
        // id's pointer is past the end here, at the first loop channel, and walks the loop channels while it
        // numbers the playing ones.
        guard slot(Self.channelCount).entity == listenerEntity else { return nil }
        for index in 0..<Self.channelCount where slot(Self.channelCount + index).allocationTime < oldest {
            oldest = slot(Self.channelCount + index).allocationTime
            chosen = index
        }
        return chosen
    }
}
