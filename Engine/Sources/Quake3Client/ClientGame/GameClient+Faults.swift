// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3VM

/// A way to make the cgame's bytecode fault on purpose, for the test of a fault mid-game (T13.6).
extension GameClient {
    /// Limits the cgame's bytecode to a number of further instructions, after which it faults; returns `true` if
    /// the cgame is bytecode; otherwise, `false`.
    ///
    /// A limit makes the machine interpret its code, counting down, even when a translation is loaded; the
    /// instruction after the last one allowed throws `VMError.Reason.budgetExhausted`, which the client
    /// handles as any fault of the module: a drop back to the menu. `nil` takes the limit away. The native cgame
    /// has no instructions to count.
    ///
    /// ```swift
    /// _ = client.limitClientGameInstructions(to: 100_000)
    /// ```
    ///
    /// - Parameter count: The instructions the module may still run, or `nil` for no limit.
    /// - Returns: Whether the limit was set.
    public func limitClientGameInstructions(to count: Int?) -> Bool {
        guard let game = clientGame.take() else { return false }
        switch consume game {
        case .bytecode(var machine):
            machine.instructionBudget = count
            clientGame = .bytecode(machine)
            return true
        case .native(let module):
            clientGame = .native(module)
            return false
        }
    }
}
