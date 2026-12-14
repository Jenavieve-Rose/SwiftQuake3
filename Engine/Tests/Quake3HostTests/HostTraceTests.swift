// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Host
import Quake3TestSupport
import Testing

/// T1.1 and part of T1.8: the clock, the startup line and the saved configuration against traces of id's
/// `common.c`.
@Suite("Host against id's code", .tags(.parity))
struct HostTraceTests {
    @Test("Every step gives id's rows", arguments: [("host-clock.txt", 90), ("startup.txt", 30)])
    func matchesReference(fixture: String, minimumSteps: Int) throws {
        let steps = try ReferenceTrace(named: fixture).steps
        #expect(steps.count >= minimumSteps)
        var host = HostReplay()
        for step in steps {
            let rows = try host.run(step)
            #expect(rows == step.rows, "\(step)")
        }
    }
}

/// A ``ConsoleReplay`` that also runs the steps of the clock, the startup line and the configuration.
///
/// ```swift
/// var host = HostReplay()
/// let rows = try host.run(step)
/// ```
private struct HostReplay {
    /// The console that runs every other step.
    var console = ConsoleReplay()

    /// The clock.
    var clock = HostClock()

    /// The startup line of the last `startup` step.
    var startup = StartupLine("")

    /// Runs one step.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows the port gives.
    /// - Throws: ``EngineError`` from a step that sets variables.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        switch step.verb {
        case "hostvars": try registerHostVariables()
        case "frame": runFrame(readingTimes: step.fields.compactMap { Int32($0) })
        case "startup": startup = StartupLine(step.field(0))
        case "startupvar":
            try startup.setVariables(named: step.fields.first, in: &console.variables)
        case "safemode": console.record(["safemode", startup.takeSafeMode() ? "yes" : "no"])
        case "startupcommands":
            console.record(["added", startup.addCommands(to: &console) ? "yes" : "no"])
        case "config":
            let configuration = Configuration(bindings: console.bindings, variables: console.variables)
            console.record(["open", Configuration.fileName])
            for line in configuration.text.split(separator: "\n") { console.record(["write", line + "\n"]) }
        default: return console.run(step)
        }
        return console.takeRows()
    }

    /// Registers the variables that pace a frame, as `Com_Init` does.
    ///
    /// - Throws: ``EngineError`` when there is no room for them.
    private mutating func registerHostVariables() throws {
        try console.variables.register("dedicated", defaultValue: "0", flags: .latched)
        try console.variables.register("com_maxfps", defaultValue: "85", flags: .archive)
        for name in ["fixedtime", "timedemo", "com_cameraMode"] {
            try console.variables.register(name, defaultValue: "0", flags: .cheat)
        }
        try console.variables.register("timescale", defaultValue: "1", flags: [.cheat, .systemInfo])
        try console.variables.register("sv_running", defaultValue: "0", flags: .readOnly)
    }

    /// Runs the clock until it starts a frame, and records how many times that took.
    ///
    /// - Parameter times: The times the clock reads, in order.
    private mutating func runFrame(readingTimes times: [Int32]) {
        let pacing = FramePacing(variables: console.variables)
        for (index, time) in times.enumerated() {
            guard let elapsed = clock.advance(to: time, pacing: pacing) else { continue }
            let frame = pacing.gameTime(for: elapsed)
            if let warning = frame.warning { console.print(warning) }
            console.record(["frame", "\(index + 1) \(elapsed) \(frame.milliseconds) \(time)"])
            return
        }
        console.record(["frame", "never started"])
    }
}
