// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Synchronization

/// Counts of what the renderer's frames did, for tests, audits and the console.
///
/// ``MetalRenderer`` keeps one in ``MetalRenderer/statistics`` and adds to it each frame.
///
/// ```swift
/// try renderer.drawFrame(clearingTo: SIMD4(0, 0, 0, 1))
/// print(renderer.statistics.slotWaits)
/// ```
public struct FrameStatistics: Equatable, Sendable {
    /// The number of frames committed.
    public var framesDrawn = 0

    /// The number of frames committed with no target, because the surface had none to give.
    public var framesNotShown = 0

    /// The number of frames that had to wait for the GPU to finish an earlier frame before starting.
    ///
    /// It stays 0 while the GPU keeps up (audit A9.3).
    public var slotWaits = 0
}

/// The errors the GPU reports for committed command buffers.
///
/// Metal calls each commit's feedback handler on a queue of its own, so the log is shared between that queue
/// and the renderer behind a lock. The renderer checks it at the start of every frame and in
/// ``MetalRenderer/waitUntilIdle()``.
///
/// ```swift
/// let faults = GPUFaultLog()
/// faults.record("Frame 3: page fault")
/// try faults.check()  // throws EngineError.fatal
/// ```
final class GPUFaultLog: Sendable {
    /// The messages recorded and not yet thrown, oldest first.
    private let messages = Mutex<[String]>([])

    /// Records a message from a feedback handler.
    ///
    /// - Parameter message: What the GPU reported, with the frame's number.
    func record(_ message: String) {
        messages.withLock { $0.append(message) }
    }

    /// Throws the first recorded error, and forgets them all.
    ///
    /// - Throws: `EngineError.fatal` with the first message, when there is one.
    func check() throws(EngineError) {
        let first = messages.withLock { messages in
            defer { messages.removeAll() }
            return messages.first
        }
        if let first { throw EngineError.fatal("The GPU reported an error: \(first)") }
    }
}
