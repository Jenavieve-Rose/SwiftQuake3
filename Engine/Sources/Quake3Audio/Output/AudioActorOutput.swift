// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// The actor that drives the audio output, so that PHASE's work never runs in the client's frame
/// (design doc 13.8, D-11).
///
/// It has a serial queue of its own. ``AudioActorOutput`` sends it the output's calls in the order the client
/// makes them.
///
/// ```swift
/// AudioActor.shared.perform { output.play(frame) }
/// ```
@globalActor
public actor AudioActor {
    /// The one audio actor.
    public static let shared = AudioActor()

    /// The queue the actor's work runs on, in the order it was sent.
    private let queue = DispatchSerialQueue(label: "SwiftQuake3.audio", qos: .userInteractive)

    /// The actor's executor: ``queue``.
    ///
    /// The queue is a stored constant of the actor, so it outlives every job the executor runs; that is what
    /// `asUnownedSerialExecutor()` needs.
    public nonisolated var unownedExecutor: UnownedSerialExecutor { unsafe queue.asUnownedSerialExecutor() }

    /// Runs work on the actor's queue after everything sent before it, without waiting for it.
    ///
    /// The work goes straight onto the queue that is the actor's executor, so it runs on the actor's thread, one
    /// job at a time with the actor's own, in the order calls were made; tasks sent to an actor promise no order.
    ///
    /// - Parameter work: The work.
    public nonisolated func perform(_ work: @escaping @Sendable () -> Void) {
        queue.async(execute: work)
    }
}

/// An audio output whose calls run on the ``AudioActor`` instead of the caller's thread.
///
/// The app wraps the PHASE output in one, so a frame's placement and PHASE's engine updates run beside the next
/// client frame rather than inside it. Calls keep their order. The output it wraps isn't `Sendable`; once
/// wrapped, only the audio actor's queue touches it, one call at a time, which is what the unchecked conformance
/// of ``Wrapped`` rests on.
///
/// ```swift
/// let sound = DirectedSoundSystem(read: read, milliseconds: clock) { mode in
///     AudioActorOutput(wrapping: try PHASEAudioOutput(mode: mode))
/// }
/// ```
public final class AudioActorOutput: AudioOutput {
    /// The output as it crosses to the audio actor's queue, which alone uses it from then on.
    @unsafe
    struct Wrapped: @unsafe @unchecked Sendable {
        /// The output.
        let output: any AudioOutput
    }

    /// The output the calls go to, used only on the audio actor's queue.
    private let output: any AudioOutput

    /// Creates an output that sends every call to `output` on the audio actor.
    ///
    /// - Parameter output: The output, which the caller no longer uses.
    public init(wrapping output: any AudioOutput) { self.output = output }

    /// Loads sounds into the wrapped output, on the audio actor.
    ///
    /// - Parameter sounds: The sounds, in registration order.
    public func load(_ sounds: [AudioFrame.NewSound]) {
        let wrapped = unsafe Wrapped(output: output)
        AudioActor.shared.perform { unsafe wrapped.output.load(sounds) }
    }

    /// Plays a frame on the wrapped output, on the audio actor.
    ///
    /// - Parameter frame: The frame.
    public func play(_ frame: AudioFrame) {
        let wrapped = unsafe Wrapped(output: output)
        AudioActor.shared.perform { unsafe wrapped.output.play(frame) }
    }

    /// Shuts the wrapped output down on the audio actor, after the calls before it.
    public func shutdown() {
        let wrapped = unsafe Wrapped(output: output)
        AudioActor.shared.perform { unsafe wrapped.output.shutdown() }
    }
}
