// SPDX-License-Identifier: GPL-2.0-or-later

/// The values that a running procedure works with (`stack` and `opStack`, `vm_interpreted.c`).
///
/// It is a local variable of the interpreter, so it costs no allocation. Slot 0 is never pushed to: id leaves it
/// free, so that an instruction with two values can read below the first. What is popped stays in its slot, and a
/// push that sets no value uncovers it again.
struct OperandStack {
    /// The number of slots, the free one among them (`MAX_STACK`).
    static let capacity = 256

    /// The slots.
    ///
    /// An index is cut to eight bits, so it can't leave them.
    private var slots = InlineArray<256, Int32>(repeating: 0)

    /// The slot of the topmost value, or 0 when there is none.
    ///
    /// It can be out of range by two until the interpreter checks it, which it does after every instruction.
    var top = 0

    /// Accesses a slot by its distance below the topmost.
    ///
    /// - Parameter distance: 0 for the topmost value, 1 for the one below.
    subscript(below distance: Int) -> Int32 {
        @inline(__always) get { slots[(top &- distance) & 255] }
        @inline(__always) set { slots[(top &- distance) & 255] = newValue }
    }

    /// Puts a value on top.
    ///
    /// - Parameter value: The value.
    @inline(__always)
    mutating func push(_ value: Int32) {
        top &+= 1
        self[below: 0] = value
    }
}
