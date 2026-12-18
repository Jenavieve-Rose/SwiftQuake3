// SPDX-License-Identifier: GPL-2.0-or-later

/// The instants at which the host's loop starts frames while `com_maxfps` limits the frame rate.
///
/// id's `Com_Frame` (`common.c`) limits the rate with its millisecond clock alone: a frame starts once
/// `1000 / com_maxfps` whole milliseconds have passed, so `com_maxfps 120` runs frames every 8 ms, 125 a second,
/// which drift against a 120 Hz display and show one frame twice about every 200 ms. The schedule spaces starts
/// exactly one ``FramePacing/frameInterval`` apart on the continuous clock instead, so 120 gives 120 frames a
/// second. ``HostClock`` still decides, in whole milliseconds, whether a frame runs and how long it was.
///
/// The loop asks for ``start(now:interval:)``, sleeps until that instant, runs the frame, and reports it with
/// ``frameRan(now:)``; after a frame that didn't run (too soon for the millisecond clock) it asks again and gets
/// the same instant. A frame that runs late is caught up on the next one; one more than a whole interval late
/// starts the schedule again from that frame, so the loop never runs a burst of frames to make up time.
///
/// ```swift
/// var schedule = FrameSchedule()
/// if let start = schedule.start(now: .now, interval: pacing.frameInterval) {
///     try? await Task.sleep(until: start, tolerance: .zero, clock: .continuous)
/// }
/// let attempt = ContinuousClock.now
/// if await runFrame(at: link.milliseconds()) { schedule.frameRan(now: attempt) }
/// ```
struct FrameSchedule: Equatable, Sendable {
    /// The instant the next frame is due, or `nil` before the first frame and after the limit changes.
    private var due: ContinuousClock.Instant?

    /// The interval ``due`` was scheduled with, or `nil` when the rate isn't limited.
    private var interval: Duration?

    /// Returns the instant the next frame should start, or `nil` when it should start at once.
    ///
    /// A changed `interval` (a new `com_maxfps`) starts the schedule again, with the next frame at once.
    ///
    /// - Parameters:
    ///   - now: The current instant of the continuous clock.
    ///   - interval: The time from one frame's start to the next, or `nil` when the rate isn't limited.
    /// - Returns: The start, when it is later than `now`; otherwise `nil`.
    mutating func start(now: ContinuousClock.Instant, interval: Duration?) -> ContinuousClock.Instant? {
        if interval != self.interval {
            self.interval = interval
            due = nil
        }
        guard let due, due > now else { return nil }
        return due
    }

    /// Schedules the frame after the one that ran.
    ///
    /// The next frame is due one interval after this one was due, so starts stay evenly spaced even when a frame
    /// wakes a little late. When that instant is already more than an interval past, the schedule starts again
    /// one interval after `now`.
    ///
    /// - Parameter now: The instant the frame that ran started.
    mutating func frameRan(now: ContinuousClock.Instant) {
        guard let interval else {
            due = nil
            return
        }
        let next = (due ?? now) + interval
        due = next < now ? now + interval : next
    }
}
