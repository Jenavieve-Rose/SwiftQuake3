// SPDX-License-Identifier: GPL-2.0-or-later

/// The samples the 2D screen keeps from frame to frame for the lagometer and the frame-rate counter
/// (`lagometer_t` and the statics of `CG_DrawFPS`, `cg_draw.c`).
///
/// Each frame adds how far the drawn time is past the latest snapshot; each snapshot, or each one
/// dropped, adds its ping and flags. The lagometer draws the last 48 or so of each ring, newest on the
/// right. In id these are file-scope statics, zeroed when the module loads; here they live in the
/// module's ``ClientGameScreen``, which is made new at the same time.
///
/// ```swift
/// screen.meters.addFrame(offset: view.time - view.latestSnapshotTime)
/// ```
struct ClientGameMeters: Sendable {
    /// For each of the last ``sampleCount`` frames, the drawn time minus the latest snapshot's, in
    /// milliseconds: positive while extrapolating, negative while interpolating (`frameSamples`).
    var frameSamples = [Int32](repeating: 0, count: ClientGameMeters.sampleCount)

    /// The number of frames sampled so far; the next goes at this modulo ``sampleCount`` (`frameCount`).
    var frameCount: Int32 = 0

    /// For each of the last snapshots, its `SNAPFLAG_*` bits (`snapshotFlags`).
    var snapshotFlags = [Int32](repeating: 0, count: ClientGameMeters.sampleCount)

    /// For each of the last snapshots, its ping in milliseconds, or −1 for one that was dropped
    /// (`snapshotSamples`).
    var snapshotSamples = [Int32](repeating: 0, count: ClientGameMeters.sampleCount)

    /// The number of snapshots sampled so far (`snapshotCount`).
    var snapshotCount: Int32 = 0

    /// The milliseconds each of the last four frames took, for the frame rate (`previousTimes`).
    var frameTimes = [Int32](repeating: 0, count: ClientGameMeters.frameRateFrames)

    /// The number of frames timed so far (`index`).
    var frameTimeIndex: Int32 = 0

    /// The engine's clock at the last timed frame, in milliseconds (`previous`).
    var previousFrameClock: Int32 = 0

    /// Records how far a frame's time is past the latest snapshot (`CG_AddLagometerFrameInfo`).
    ///
    /// - Parameter offset: The drawn time minus the latest snapshot's server time, in milliseconds.
    mutating func addFrame(offset: Int32) {
        frameSamples[Int(frameCount & Self.sampleMask)] = offset
        frameCount &+= 1
    }

    /// Records a snapshot's ping and flags, or a dropped snapshot (`CG_AddLagometerSnapshotInfo`).
    ///
    /// - Parameters:
    ///   - ping: The snapshot's ping in milliseconds, or `nil` for a dropped snapshot.
    ///   - flags: The snapshot's `SNAPFLAG_*` bits; ignored for a dropped one.
    mutating func addSnapshot(ping: Int32?, flags: Int32) {
        let slot = Int(snapshotCount & Self.sampleMask)
        if let ping {
            snapshotSamples[slot] = ping
            snapshotFlags[slot] = flags
        } else {
            snapshotSamples[slot] = -1
        }
        snapshotCount &+= 1
    }

    /// The number of samples in each ring (`LAG_SAMPLES`).
    static let sampleCount = 128

    /// The mask that turns a count into a ring slot (`LAG_SAMPLES - 1`).
    static let sampleMask = Int32(sampleCount - 1)

    /// The number of frames the frame rate averages over (`FPS_FRAMES`).
    static let frameRateFrames = 4
}
