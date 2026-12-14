// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// One field of a state that is sent between machines, and how (`netField_t`, `msg.c`).
///
/// A state has one table of these in the order of the protocol. Writing and reading both go through it, so the two
/// can't disagree. Two values are equal when their bits are: -0 is a change from 0, and a value that isn't a number
/// is no change from itself.
///
/// ```swift
/// let field = StateField<EntityState>.integer(\.event, width: 10)
/// field.bits(of: entity)  // the event's number
/// ```
enum StateField<State>: Sendable {
    /// A number without a sign, in a fixed number of bits.
    case integer(any WritableKeyPath<State, Int32> & Sendable, width: Int)

    /// A number with a sign, in a fixed number of bits (a negative width in id's table).
    case signed(any WritableKeyPath<State, Int32> & Sendable, width: Int)

    /// A float, in 13 bits when it is a small whole number and in 32 otherwise (a width of 0 in id's table).
    case float(any WritableKeyPath<State, Float> & Sendable)

    /// Returns the field's value as plain bits.
    ///
    /// - Parameter state: The state.
    /// - Returns: The bits.
    func bits(of state: State) -> UInt32 {
        switch self {
        case .integer(let path, _), .signed(let path, _): UInt32(bitPattern: state[keyPath: path])
        case .float(let path): state[keyPath: path].bitPattern
        }
    }

    /// Changes the field's value.
    ///
    /// - Parameters:
    ///   - bits: The new value as plain bits.
    ///   - state: The state to change.
    func set(_ bits: UInt32, in state: inout State) {
        switch self {
        case .integer(let path, _), .signed(let path, _): state[keyPath: path] = Int32(bitPattern: bits)
        case .float(let path): state[keyPath: path] = Float(bitPattern: bits)
        }
    }
}

/// The short form of floats: a whole number from -4096 to 4095 is sent in 13 bits (`FLOAT_INT_BITS`, `msg.c`).
///
/// It has no cases because it is never instantiated.
enum ShortFloat {
    /// The number of bits.
    static let width = 13

    /// What is added before sending, so that the number has no sign (`FLOAT_INT_BIAS`).
    static let bias: Int32 = 1 << 12

    /// Returns the bits to send for a float.
    ///
    /// - Parameter value: The float.
    /// - Returns: The bits, or `nil` when the float doesn't have a short form.
    static func encoded(_ value: Float) -> Int32? {
        guard let whole = Int32(exactly: value), -bias..<bias ~= whole else { return nil }
        return whole + bias
    }
}

extension MessageWriter {
    /// Writes a float in its short form or in full, after a bit that says which.
    ///
    /// - Parameter value: The float.
    mutating func writeFloatField(_ value: Float) {
        if let short = ShortFloat.encoded(value) {
            write(false)
            write(short, width: ShortFloat.width)
        } else {
            write(true)
            write(value.bitPattern)
        }
    }

    /// Writes what differs between two states, field by field: the number of fields up to the last that changed, then
    /// for each a bit that says whether it did, and its value.
    ///
    /// - Parameters:
    ///   - fields: The state's table.
    ///   - state: The new state.
    ///   - previous: The state the other side has.
    ///   - changeCount: The number of fields up to the last that changed.
    ///   - writeValue: Writes the new value of a field.
    mutating func writeChanges<State>(
        _ fields: [StateField<State>], of state: State, from previous: State, changeCount: Int,
        writeValue: (inout MessageWriter, StateField<State>) -> Void
    ) {
        write(UInt8(truncatingIfNeeded: changeCount))
        for field in fields.prefix(changeCount) {
            let isChanged = field.bits(of: state) != field.bits(of: previous)
            write(isChanged)
            if isChanged { writeValue(&self, field) }
        }
    }
}

extension MessageReader {
    /// Reads a float in its short form or in full.
    ///
    /// - Returns: The float.
    /// - Throws: ``MalformedDataError`` when the message ends first.
    mutating func readFloatField() throws(MalformedDataError) -> Float {
        if try readBit() { return Float(bitPattern: try read()) }
        return Float(try read(width: ShortFloat.width) - ShortFloat.bias)
    }

    /// Reads the fields that differ from a state this side already has.
    ///
    /// - Parameters:
    ///   - fields: The state's table.
    ///   - state: The state to change.
    ///   - readValue: Reads the new value of a field as plain bits.
    /// - Throws: ``MalformedDataError`` when the message ends first, or claims more fields than there are. id believes
    ///   the number and writes past the state.
    mutating func readChanges<State>(
        _ fields: [StateField<State>], in state: inout State,
        readValue: (inout MessageReader, StateField<State>) throws(MalformedDataError) -> UInt32
    ) throws(MalformedDataError) {
        let changeCount = Int(try read() as UInt8)
        guard changeCount <= fields.count else { throw malformed("\(changeCount) of \(fields.count) fields") }
        for field in fields.prefix(changeCount) where try readBit() {
            field.set(try readValue(&self, field), in: &state)
        }
    }
}

extension Array {
    /// Returns the number of fields up to the last that differs between two states.
    ///
    /// - Parameters:
    ///   - state: A state.
    ///   - previous: Another.
    /// - Returns: The number, 0 when no field differs.
    func changeCount<State>(of state: State, from previous: State) -> Int where Element == StateField<State> {
        (lastIndex { $0.bits(of: state) != $0.bits(of: previous) } ?? -1) + 1
    }
}
