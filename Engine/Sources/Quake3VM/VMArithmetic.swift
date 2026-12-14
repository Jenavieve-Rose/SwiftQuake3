// SPDX-License-Identifier: GPL-2.0-or-later

/// What the instructions of the virtual machine make of their values, with C's rules as id's machines had them.
///
/// The interpreter and the translated modules both call these, so they can't disagree. Every value is the 32 bits
/// of a slot of the operand stack. An integer that doesn't fit wraps around, and a float is its bit pattern. It has
/// no cases because it is never instantiated.
///
/// ```swift
/// VMArithmetic.add(.max, 1)                    // Int32.min
/// VMArithmetic.integerFromFloat(0x4020_0000)   // 2, from 2.5
/// ```
public enum VMArithmetic {
    /// Returns the float that a value holds.
    ///
    /// - Parameter value: The value.
    /// - Returns: The float.
    @inlinable
    public static func float(_ value: Int32) -> Float { Float(bitPattern: UInt32(bitPattern: value)) }

    /// Returns the bits of a float.
    ///
    /// - Parameter float: The float.
    /// - Returns: The value to keep on the operand stack.
    @inlinable
    public static func bits(_ float: Float) -> Int32 { Int32(bitPattern: float.bitPattern) }

    /// Returns the sum of two integers.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func add(_ first: Int32, _ second: Int32) -> Int32 { first &+ second }

    /// Returns the difference of two integers.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func subtract(_ first: Int32, _ second: Int32) -> Int32 { first &- second }

    /// Returns the product of two integers, which has the same bits signed and unsigned.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func multiply(_ first: Int32, _ second: Int32) -> Int32 { first &* second }

    /// Returns the quotient of two signed integers, without its fraction.
    ///
    /// The second value must not be zero. The lowest number divided by -1 gives itself, as on arm64.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func divide(_ first: Int32, _ second: Int32) -> Int32 {
        first.dividedReportingOverflow(by: second).partialValue
    }

    /// Returns the quotient of two unsigned integers.
    ///
    /// The second value must not be zero.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func divideUnsigned(_ first: Int32, _ second: Int32) -> Int32 {
        Int32(bitPattern: UInt32(bitPattern: first) / UInt32(bitPattern: second))
    }

    /// Returns the remainder of two signed integers, with the first one's sign.
    ///
    /// The second value must not be zero.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func remainder(_ first: Int32, _ second: Int32) -> Int32 {
        first.remainderReportingOverflow(dividingBy: second).partialValue
    }

    /// Returns the remainder of two unsigned integers.
    ///
    /// The second value must not be zero.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func remainderUnsigned(_ first: Int32, _ second: Int32) -> Int32 {
        Int32(bitPattern: UInt32(bitPattern: first) % UInt32(bitPattern: second))
    }

    /// Returns the bits set in both values.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func and(_ first: Int32, _ second: Int32) -> Int32 { first & second }

    /// Returns the bits set in either value.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func or(_ first: Int32, _ second: Int32) -> Int32 { first | second }

    /// Returns the bits set in only one of two values.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func exclusiveOr(_ first: Int32, _ second: Int32) -> Int32 { first ^ second }

    /// Returns the first value shifted left by the second.
    ///
    /// Only the lowest five bits of the second value count, as on every processor id shipped for.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func shiftLeft(_ first: Int32, _ second: Int32) -> Int32 { first &<< second }

    /// Returns the first value shifted right by the second, with its sign kept.
    ///
    /// Only the lowest five bits of the second value count, as on every processor id shipped for.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func shiftRight(_ first: Int32, _ second: Int32) -> Int32 { first &>> second }

    /// Returns the first value shifted right by the second, with zeros added.
    ///
    /// Only the lowest five bits of the second value count, as on every processor id shipped for.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func shiftRightUnsigned(_ first: Int32, _ second: Int32) -> Int32 {
        Int32(bitPattern: UInt32(bitPattern: first) &>> UInt32(bitPattern: second))
    }

    /// Returns the sum of two floats.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func addFloat(_ first: Int32, _ second: Int32) -> Int32 { bits(float(first) + float(second)) }

    /// Returns the difference of two floats.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func subtractFloat(_ first: Int32, _ second: Int32) -> Int32 { bits(float(first) - float(second)) }

    /// Returns the product of two floats.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func multiplyFloat(_ first: Int32, _ second: Int32) -> Int32 { bits(float(first) * float(second)) }

    /// Returns the quotient of two floats.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: The bits of the result.
    @inlinable
    public static func divideFloat(_ first: Int32, _ second: Int32) -> Int32 { bits(float(first) / float(second)) }

    /// Returns a signed integer negated.
    ///
    /// - Parameter value: The value.
    /// - Returns: The bits of the result.
    @inlinable
    public static func negate(_ value: Int32) -> Int32 { 0 &- value }

    /// Returns a value with every bit inverted.
    ///
    /// id's interpreter leaves the value on the stack and writes the result below it. Its compiler, which the game
    /// shipped with, does what this does (`vm_x86.c`).
    ///
    /// - Parameter value: The value.
    /// - Returns: The bits of the result.
    @inlinable
    public static func complement(_ value: Int32) -> Int32 { ~value }

    /// Returns the lowest byte of a value as a signed number.
    ///
    /// - Parameter value: The value.
    /// - Returns: The bits of the result.
    @inlinable
    public static func signExtend8(_ value: Int32) -> Int32 { Int32(Int8(truncatingIfNeeded: value)) }

    /// Returns the lowest two bytes of a value as a signed number.
    ///
    /// - Parameter value: The value.
    /// - Returns: The bits of the result.
    @inlinable
    public static func signExtend16(_ value: Int32) -> Int32 { Int32(Int16(truncatingIfNeeded: value)) }

    /// Returns a float negated.
    ///
    /// - Parameter value: The value.
    /// - Returns: The bits of the result.
    @inlinable
    public static func negateFloat(_ value: Int32) -> Int32 { bits(-float(value)) }

    /// Returns a signed integer as the nearest float.
    ///
    /// - Parameter value: The value.
    /// - Returns: The bits of the result.
    @inlinable
    public static func floatFromInteger(_ value: Int32) -> Int32 { bits(Float(value)) }

    /// Returns a float as a signed integer, without its fraction.
    ///
    /// One that doesn't fit, or isn't a number, gives the lowest integer, as on x86.
    ///
    /// - Parameter value: The value.
    /// - Returns: The bits of the result.
    @inlinable
    public static func integerFromFloat(_ value: Int32) -> Int32 {
        let float = float(value)
        return float >= -2_147_483_648 && float < 2_147_483_648 ? Int32(float) : .min
    }
}
