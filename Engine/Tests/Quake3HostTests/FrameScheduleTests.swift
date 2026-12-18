// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Testing

@testable import Quake3Host

/// The host loop's frame schedule: exact `1/com_maxfps` spacing where id's millisecond clock rounded it down.
@Suite("Frame schedule")
struct FrameScheduleTests {
    /// The instant every test's clock starts from.
    private let origin = ContinuousClock.now

    @Test("com_maxfps 120 starts exactly 120 frames a second, where id's clock started 125")
    func exactRate() throws {
        let pacing = try Self.pacing(maximumFrameRate: 120)
        #expect(pacing.minimumFrameTime == 8)
        let interval = try #require(pacing.frameInterval)
        var schedule = FrameSchedule()
        var now = origin
        var starts: [ContinuousClock.Instant] = []
        for _ in 0...120 {
            if let start = schedule.start(now: now, interval: interval) { now = start }
            starts.append(now)
            schedule.frameRan(now: now)
        }
        // The 121st frame starts a second after the first, to within the interval's rounding to attoseconds.
        let second = starts[120] - starts[0]
        #expect(second <= .seconds(1) && second > .seconds(1) - .nanoseconds(1))
        for (index, start) in starts.enumerated() {
            #expect(start == origin + interval * index)
        }
    }

    @Test("A frame that wakes late is caught up on the next, and one a whole interval late restarts the schedule")
    func lateFrames() throws {
        let interval = Duration.milliseconds(8)
        var schedule = FrameSchedule()
        #expect(schedule.start(now: origin, interval: interval) == nil)
        schedule.frameRan(now: origin)
        let late = origin + .milliseconds(11)
        #expect(schedule.start(now: late, interval: interval) == nil)
        schedule.frameRan(now: late)
        // Due at 16 ms, one interval after the frame due at 8 ms, not at 19.
        #expect(schedule.start(now: late, interval: interval) == origin + .milliseconds(16))
        let veryLate = origin + .milliseconds(30)
        schedule.frameRan(now: veryLate)
        #expect(schedule.start(now: veryLate, interval: interval) == veryLate + interval)
    }

    @Test("A frame that didn't run keeps its start; a new limit or no limit starts at once")
    func retriesAndChanges() {
        var schedule = FrameSchedule()
        _ = schedule.start(now: origin, interval: .milliseconds(8))
        schedule.frameRan(now: origin)
        let due = origin + .milliseconds(8)
        #expect(schedule.start(now: origin, interval: .milliseconds(8)) == due)
        #expect(schedule.start(now: origin + .milliseconds(1), interval: .milliseconds(8)) == due)
        #expect(schedule.start(now: origin, interval: .milliseconds(4)) == nil)
        #expect(schedule.start(now: origin, interval: nil) == nil)
        schedule.frameRan(now: origin)
        #expect(schedule.start(now: origin, interval: nil) == nil)
    }

    @Test("No limit under com_maxfps 0, a timedemo or a dedicated server")
    func unlimited() throws {
        #expect(try Self.pacing(maximumFrameRate: 0).frameInterval == nil)
        #expect(try Self.pacing(maximumFrameRate: 120, timedemo: true).frameInterval == nil)
        #expect(try Self.pacing(maximumFrameRate: 120, dedicated: true).frameInterval == nil)
        #expect(try Self.pacing(maximumFrameRate: 240).frameInterval == .seconds(1) / 240)
    }

    /// Returns the pacing that the given settings make.
    ///
    /// - Parameters:
    ///   - maximumFrameRate: `com_maxfps`.
    ///   - timedemo: Whether `timedemo` is set.
    ///   - dedicated: Whether `dedicated` is set.
    /// - Returns: The pacing.
    /// - Throws: An error when a variable can't be registered.
    private static func pacing(
        maximumFrameRate: Int, timedemo: Bool = false, dedicated: Bool = false
    ) throws -> FramePacing {
        var variables = ConsoleVariables()
        try variables.register("com_maxfps", defaultValue: "\(maximumFrameRate)", flags: .archive)
        try variables.register("timedemo", defaultValue: timedemo ? "1" : "0", flags: .cheat)
        try variables.register("dedicated", defaultValue: dedicated ? "1" : "0", flags: .latched)
        return FramePacing(variables: variables)
    }
}
