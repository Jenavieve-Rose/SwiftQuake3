// SPDX-License-Identifier: GPL-2.0-or-later

extension VMArithmetic {
    /// Returns whether two integers are the same.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isEqual(_ first: Int32, _ second: Int32) -> Bool { first == second }

    /// Returns whether two integers differ.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isNotEqual(_ first: Int32, _ second: Int32) -> Bool { first != second }

    /// Returns whether a signed integer is less than another.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isLess(_ first: Int32, _ second: Int32) -> Bool { first < second }

    /// Returns whether a signed integer is at most another.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isLessOrEqual(_ first: Int32, _ second: Int32) -> Bool { first <= second }

    /// Returns whether a signed integer is greater than another.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isGreater(_ first: Int32, _ second: Int32) -> Bool { first > second }

    /// Returns whether a signed integer is at least another.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isGreaterOrEqual(_ first: Int32, _ second: Int32) -> Bool { first >= second }

    /// Returns whether an unsigned integer is less than another.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isLessUnsigned(_ first: Int32, _ second: Int32) -> Bool {
        UInt32(bitPattern: first) < UInt32(bitPattern: second)
    }

    /// Returns whether an unsigned integer is at most another.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isLessOrEqualUnsigned(_ first: Int32, _ second: Int32) -> Bool {
        UInt32(bitPattern: first) <= UInt32(bitPattern: second)
    }

    /// Returns whether an unsigned integer is greater than another.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isGreaterUnsigned(_ first: Int32, _ second: Int32) -> Bool {
        UInt32(bitPattern: first) > UInt32(bitPattern: second)
    }

    /// Returns whether an unsigned integer is at least another.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isGreaterOrEqualUnsigned(_ first: Int32, _ second: Int32) -> Bool {
        UInt32(bitPattern: first) >= UInt32(bitPattern: second)
    }

    /// Returns whether two floats are equal.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isEqualFloat(_ first: Int32, _ second: Int32) -> Bool { float(first) == float(second) }

    /// Returns whether two floats differ, as anything does from what is not a number.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isNotEqualFloat(_ first: Int32, _ second: Int32) -> Bool { float(first) != float(second) }

    /// Returns whether a float is less than another.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isLessFloat(_ first: Int32, _ second: Int32) -> Bool { float(first) < float(second) }

    /// Returns whether a float is at most another.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isLessOrEqualFloat(_ first: Int32, _ second: Int32) -> Bool { float(first) <= float(second) }

    /// Returns whether a float is greater than another.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isGreaterFloat(_ first: Int32, _ second: Int32) -> Bool { float(first) > float(second) }

    /// Returns whether a float is at least another.
    ///
    /// - Parameters:
    ///   - first: The value pushed first.
    ///   - second: The value on top.
    /// - Returns: `true` if the comparison holds; otherwise, `false`.
    @inlinable
    public static func isGreaterOrEqualFloat(_ first: Int32, _ second: Int32) -> Bool { float(first) >= float(second) }
}
