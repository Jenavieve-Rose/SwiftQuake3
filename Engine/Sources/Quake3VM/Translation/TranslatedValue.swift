// SPDX-License-Identifier: GPL-2.0-or-later

/// What the translator knows about a value on the operand stack.
enum TranslatedValue: Hashable, Sendable {
    /// A number.
    case constant(Int32)

    /// An address in the procedure's frame, by its distance from the start.
    case frameAddress(Int32)

    /// What a slot of the operand stack held when the block began.
    case slot(Int)

    /// The result of a step of the block.
    case step(Int)

    /// The value in generated Swift.
    var text: String {
        switch self {
        case .constant(let number): String(number)
        case .frameAddress(0): "sp"
        case .frameAddress(let offset): "sp &+ \(offset)"
        case .slot(let slot): "v\(slot)"
        case .step(let step): "t\(step)"
        }
    }

    /// Returns the sum of two values if it is as simple as they are.
    ///
    /// - Parameter other: The other value.
    /// - Returns: A constant or an address in the frame, or `nil` when the program must add them.
    func adding(_ other: TranslatedValue) -> TranslatedValue? {
        switch (self, other) {
        case (.constant(let first), .constant(let second)): .constant(first &+ second)
        case (.frameAddress(let offset), .constant(let number)), (.constant(let number), .frameAddress(let offset)):
            .frameAddress(offset &+ number)
        default: nil
        }
    }
}

/// A statement of generated Swift that stands for an instruction or two.
struct TranslatedStep: Sendable {
    /// The number of the constant that keeps its result, or `nil` for a statement without one.
    let result: Int?

    /// The values that the text uses.
    let operands: [TranslatedValue]

    /// The expression or the statement.
    let text: String

    /// A Boolean value that indicates whether the step can be left out when nothing uses its result.
    let isPure: Bool
}
