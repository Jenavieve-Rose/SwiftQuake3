// SPDX-License-Identifier: GPL-2.0-or-later
import PHASE

extension PHASEAudioOutput {
    /// The identifier of a placed event's meta-parameter for its send to the early reflections.
    static let earlySendParameter = "earlySend"

    /// The identifier of a placed event's meta-parameter for its send to the late reverb.
    static let lateSendParameter = "lateSend"

    /// Applies the reverb settings: the engine's room, and every placed sound's send when `s_reverbLevel` changed.
    ///
    /// Classic mode has no reverb: its mixer sends nothing and its room is none. Sounds at the listener, music and
    /// streamed samples play on channel mixers, which never reach the reverb.
    ///
    /// - Parameter settings: The frame's settings.
    func applyReverb(_ settings: AudioSettings) {
        let preset = mode == .spatial ? Self.enginePreset(for: settings.reverbPreset) : .none
        if engine.defaultReverbPreset != preset { engine.defaultReverbPreset = preset }
        let level = mode == .spatial ? Double(min(max(settings.reverbLevel, 0), 1)) : 0
        guard level != reverbSend else { return }
        reverbSend = level
        for event in events.compactMap(\.self) + finishingEvents + loopVoices.values.map(\.event) {
            setReverbSend(of: event)
        }
    }

    /// Sets a placed event's sends to the reverb to the current level; an event at the listener has none to set.
    ///
    /// - Parameter event: The event.
    func setReverbSend(of event: PHASESoundEvent) {
        for identifier in [Self.earlySendParameter, Self.lateSendParameter] {
            event.metaParameters[identifier]?.value = reverbSend
        }
    }

    /// Returns PHASE's preset for a room.
    ///
    /// - Parameter preset: The room.
    /// - Returns: The engine preset of the same name.
    static func enginePreset(for preset: ReverbPreset) -> PHASEReverbPreset {
        switch preset {
        case .smallRoom: .smallRoom
        case .mediumRoom: .mediumRoom
        case .largeRoom: .largeRoom
        case .largeRoom2: .largeRoom2
        case .mediumChamber: .mediumChamber
        case .largeChamber: .largeChamber
        case .mediumHall: .mediumHall
        case .mediumHall2: .mediumHall2
        case .mediumHall3: .mediumHall3
        case .largeHall: .largeHall
        case .largeHall2: .largeHall2
        case .cathedral: .cathedral
        }
    }

    /// Returns a channel's send to the late reverb, or `nil` when its sound has no way to the reverb.
    ///
    /// - Parameter channel: The director's channel.
    /// - Returns: The send, 0 to 1.
    public func reverbSend(channel: Int) -> Double? {
        events[channel]?.metaParameters[Self.lateSendParameter]?.value as? Double
    }

    /// Returns a stream's send to the late reverb, or `nil` when it has no way to the reverb.
    ///
    /// - Parameter stream: The stream.
    /// - Returns: The send.
    public func reverbSend(stream: RawStream) -> Double? {
        streamVoices[stream]?.event.metaParameters[Self.lateSendParameter]?.value as? Double
    }

    /// The four-character code of the engine's reverb room, 0 for none.
    public var reverbRoomCode: UInt32 {
        engine.defaultReverbPreset == .none ? 0 : UInt32(engine.defaultReverbPreset.rawValue)
    }

    /// A Boolean value that indicates whether the engine has a reverb room.
    public var hasReverbRoom: Bool { engine.defaultReverbPreset != .none }

    /// A Boolean value that indicates whether the output pans by speaker channel rather than binaurally.
    public var isChannelBased: Bool { engine.outputSpatializationMode == .alwaysUseChannelBased }

    /// A Boolean value that indicates whether the placed sounds' mixer reaches the early reflections or late
    /// reverb.
    public var spatialMixerReachesReverb: Bool {
        !spatialMixer.spatialPipeline.flags.isDisjoint(with: [.earlyReflections, .lateReverb])
    }
}
