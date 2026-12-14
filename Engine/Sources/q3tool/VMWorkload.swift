// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3VM
import TranslatedVM

/// The work that `q3tool vm profile` gives a retail module, with a host that does nothing.
///
/// The calls are those of the retail trace in the parity checks: the module starts, draws or runs some frames, and
/// gets zeros for an answer. That is less than a real game asks for, but it is the same every time.
///
/// ```swift
/// try VMWorkload(subject).run()
/// ```
struct VMWorkload {
    /// A host that answers every system call with zero.
    private final class IdleHost: SystemCallHandler {
        /// The number of the call that reports an error, which ends the module's call.
        private let errorCall: Int32

        /// Creates a host.
        ///
        /// - Parameter errorCall: The number of the call that reports an error.
        init(errorCall: Int32) { self.errorCall = errorCall }

        /// Answers zero.
        ///
        /// - Parameters:
        ///   - number: Which call it is.
        ///   - arguments: The call's arguments.
        ///   - machine: The machine that waits.
        /// - Returns: Zero.
        /// - Throws: The module's own error.
        func perform(
            _ number: Int32, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
        ) throws(VMError.Reason) -> Int32 {
            guard number == errorCall else { return 0 }
            throw .host(.drop(try arguments.string(0, in: machine.memory)))
        }
    }

    /// The program.
    private let subject: VMTool.Subject

    /// The calls that start the module, then those of one frame.
    private let calls: [[Int32]]

    /// The number of the system call that reports an error.
    private let errorCall: Int32

    /// Creates the work for a program.
    ///
    /// - Parameter subject: The program, named as the retail module that it is.
    /// - Throws: ``ToolError`` for any other name.
    init(_ subject: VMTool.Subject) throws(ToolError) {
        guard let module = VMModule(rawValue: subject.name) else {
            throw ToolError("\(subject.name) is not one of \(VMModule.allCases.map(\.rawValue))")
        }
        self.subject = subject
        switch module {
        case .game:
            errorCall = 1
            calls = [[0, 1000, 5]] + (0..<400).map { [8, 1100 + 50 * $0] }
        case .clientGame:
            errorCall = 1
            calls = [[0, 0, 0]] + (0..<20).map { [3, 1000 + 50 * $0] }
        case .userInterface:
            errorCall = 0
            calls = [[0], [1, 0], [7, 1]] + (0..<400).map { [5, 1100 + 50 * $0] }
        }
    }

    /// Prints where the instructions go, and how long the work takes in each way to run the module.
    ///
    /// - Throws: ``ToolError`` when the module didn't run at all.
    func run() throws {
        var machine = machine(translated: false)
        machine.startProfiling()
        perform(in: &machine)
        guard let profile = machine.takeProfile(symbols: subject.symbols), profile.total > 0 else {
            throw ToolError("\(subject.name) ran nothing")
        }
        // The twenty procedures that ran the most, and the total.
        print(subject.name)
        print(profile.text.split(separator: "\n").suffix(21).joined(separator: "\n"))
        let interpreted = nanosecondsPerRound(translated: false)
        print("    interpreted  \(milliseconds(interpreted)) ms")
        let isTranslated = self.machine(translated: true).isTranslated
        guard isTranslated else {
            print("    not translated")
            return
        }
        let translated = nanosecondsPerRound(translated: true)
        print("    translated   \(milliseconds(translated)) ms, \(hundredths(interpreted / translated)) times as fast")
    }

    /// Returns a new machine for the program.
    ///
    /// - Parameter translated: Whether it may run as Swift.
    /// - Returns: The machine.
    private func machine(translated: Bool) -> VirtualMachine {
        VirtualMachine(
            program: subject.program, name: subject.name, handler: IdleHost(errorCall: errorCall),
            translation: translated ? TranslatedModules.all.first { $0.checksum == subject.program.checksum } : nil)
    }

    /// Makes every call.
    ///
    /// An error ends only the call that it is in.
    ///
    /// - Parameter machine: The machine.
    private func perform(in machine: inout VirtualMachine) {
        for call in calls { _ = try? machine.call(call[0], arguments: Array(call.dropFirst())) }
    }

    /// Returns how long the work takes at best, from a new memory each time.
    ///
    /// - Parameter translated: Whether the module may run as Swift.
    /// - Returns: The time in nanoseconds.
    private func nanosecondsPerRound(translated: Bool) -> Double {
        var machine = machine(translated: translated)
        var best = Double.infinity
        for _ in 0..<50 {
            machine.restart()
            let duration = ContinuousClock().measure { perform(in: &machine) }
            best = min(best, duration / .nanoseconds(1))
        }
        return best
    }

    /// Returns a time as text.
    ///
    /// - Parameter nanoseconds: The time.
    /// - Returns: Milliseconds with two decimals.
    private func milliseconds(_ nanoseconds: Double) -> String { hundredths(nanoseconds / 1e6) }

    /// Returns a number as text.
    ///
    /// - Parameter value: The number.
    /// - Returns: The number with at most two decimals.
    private func hundredths(_ value: Double) -> String { "\((value * 100).rounded() / 100)" }
}
