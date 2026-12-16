// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import PHASE

extension PHASEAudioOutput {
    /// Applies the console's settings: the effects' gain, silence while the game hasn't the focus, and an engine
    /// that stopped rendering started again.
    ///
    /// PHASE plays to the Mac's current output device. When the device goes away or changes, the engine can stop
    /// rendering; the next frame starts it again, at most once a second, so a missing device costs nothing.
    ///
    /// - Parameter settings: The frame's settings.
    func apply(_ settings: AudioSettings) {
        effects.gain = Double(settings.volume)
        for group in [effects, musicGroup, cinematicGroup] {
            if settings.isSilenced, !group.isMuted { group.mute() }
            if !settings.isSilenced, group.isMuted { group.unmute() }
        }
        applyReverb(settings)
        restartIfStopped()
    }

    /// Starts the engine again if it stopped rendering, at most once a second.
    func restartIfStopped() {
        guard engine.renderingState != .started else { return }
        let now = Date()
        guard now.timeIntervalSince(lastRestartAttempt) >= 1 else { return }
        lastRestartAttempt = now
        restartCount += 1
        try? engine.start()
    }

    /// A Boolean value that indicates whether the output is silenced.
    public var isSilenced: Bool { effects.isMuted }

    /// The gain of the sound effects.
    public var effectsGain: Double { effects.gain }

    /// A Boolean value that indicates whether the engine is rendering.
    public var isRendering: Bool { engine.renderingState == .started }

    /// Stops the engine's rendering as a lost output device would, for tests of the restart.
    public func pauseEngineForTesting() { engine.pause() }
}

extension PHASEAudioOutput {
    /// Returns the identifiers of the output's assets that PHASE still holds: each sound's samples and four events,
    /// and the two streams' events.
    ///
    /// After ``shutdown()`` it is empty (audit A12.3).
    ///
    /// - Parameter sounds: The sounds to look for.
    /// - Returns: The identifiers PHASE's asset registry still knows, in the order looked for.
    public func heldAssets(for sounds: [SoundHandle]) -> [String] {
        let registry = engine.assetRegistry
        let eventIdentifiers = sounds.flatMap { sound in
            [Self.assetIdentifier(for: sound)]
                + Self.eventKinds.map { kind in
                    Self.eventIdentifier(for: sound, isLocal: kind.isLocal, isLooping: kind.isLooping)
                }
        }
        let streams = [RawStream.music, .cinematic].map(Self.streamEventIdentifier)
        return (eventIdentifiers + streams).filter { registry.asset(forIdentifier: $0) != nil }
    }

    /// The number of objects in PHASE's scene: the listener, the channels' sources, the loops' sources and the
    /// walls' occluder while they are attached; 0 after ``shutdown()``.
    public var sceneObjectCount: Int { engine.rootObject.children.count }
}
