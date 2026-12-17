// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_struct.c (the stores at the end of `ReadNumber`, `ReadChar`, `ReadString`)

extension StructureField {
    /// Creates a field of one character, stored as its byte.
    ///
    /// - Parameters:
    ///   - name: The field's name.
    ///   - path: Where the byte goes.
    ///   - isUnsigned: Whether the number must be 0 to 255 rather than -128 to 127.
    ///   - bounds: Tighter limits, or `nil`.
    /// - Returns: The field.
    public static func character(
        _ name: String, _ path: any WritableKeyPath<Root, UInt8> & Sendable, isUnsigned: Bool = false,
        bounds: (minimum: Float, maximum: Float)? = nil
    ) -> Self {
        Self(name: name, kind: .character, isUnsigned: isUnsigned, bounds: bounds) { root, _, value in
            if case .integer(let number) = value { root[keyPath: path] = UInt8(truncatingIfNeeded: number) }
        }
    }

    /// Creates a field of one whole number.
    ///
    /// An unsigned number is stored with the same bits.
    ///
    /// ```swift
    /// let field = StructureField<WeaponRecord>.integer("number", \.number)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The field's name.
    ///   - path: Where the number goes.
    ///   - isUnsigned: Whether the number must be 0 to 65,535 rather than -32,768 to 32,767.
    ///   - bounds: Tighter limits, or `nil`.
    /// - Returns: The field.
    public static func integer(
        _ name: String, _ path: any WritableKeyPath<Root, Int32> & Sendable, isUnsigned: Bool = false,
        bounds: (minimum: Float, maximum: Float)? = nil
    ) -> Self {
        Self(name: name, kind: .integer, isUnsigned: isUnsigned, bounds: bounds) { root, _, value in
            if case .integer(let number) = value { root[keyPath: path] = number }
        }
    }

    /// Creates a field of up to `count` whole numbers in braces, stored into an array that already has `count`
    /// elements.
    ///
    /// - Parameters:
    ///   - name: The field's name.
    ///   - path: The array.
    ///   - count: The most numbers.
    ///   - isUnsigned: Whether the numbers must be 0 to 65,535.
    /// - Returns: The field.
    public static func integers(
        _ name: String, _ path: any WritableKeyPath<Root, [Int32]> & Sendable, count: Int, isUnsigned: Bool = false
    ) -> Self {
        Self(name: name, kind: .integer, isUnsigned: isUnsigned, arrayLength: count) { root, index, value in
            if case .integer(let number) = value, index < root[keyPath: path].count {
                root[keyPath: path][index] = number
            }
        }
    }

    /// Creates a field of one number, stored as a `Float`.
    ///
    /// ```swift
    /// let field = StructureField<WeaponRecord>.float("speed", \.speed)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The field's name.
    ///   - path: Where the number goes.
    ///   - bounds: The smallest and largest value allowed, or `nil` for any.
    /// - Returns: The field.
    public static func float(
        _ name: String, _ path: any WritableKeyPath<Root, Float> & Sendable,
        bounds: (minimum: Float, maximum: Float)? = nil
    ) -> Self {
        Self(name: name, kind: .float, bounds: bounds) { root, _, value in
            if case .float(let number) = value { root[keyPath: path] = number }
        }
    }

    /// Creates a field of up to `count` numbers in braces, stored into an array that already has `count` elements.
    ///
    /// - Parameters:
    ///   - name: The field's name.
    ///   - path: The array.
    ///   - count: The most numbers.
    /// - Returns: The field.
    public static func floats(_ name: String, _ path: any WritableKeyPath<Root, [Float]> & Sendable, count: Int) -> Self
    {
        Self(name: name, kind: .float, arrayLength: count) { root, index, value in
            if case .float(let number) = value, index < root[keyPath: path].count {
                root[keyPath: path][index] = number
            }
        }
    }

    /// Creates a field of up to three numbers in braces, stored into a vector, as id's `vec3_t` fields.
    ///
    /// ```swift
    /// let field = StructureField<ItemRecord>.vector("mins", \.mins)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The field's name.
    ///   - path: The vector.
    /// - Returns: The field.
    public static func vector(_ name: String, _ path: any WritableKeyPath<Root, SIMD3<Float>> & Sendable) -> Self {
        Self(name: name, kind: .float, arrayLength: 3) { root, index, value in
            if case .float(let number) = value { root[keyPath: path][index] = number }
        }
    }

    /// Creates a field of one string, of at most 79 bytes (`MAX_STRINGFIELD`).
    ///
    /// ```swift
    /// let field = StructureField<WeaponRecord>.string("name", \.name)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The field's name.
    ///   - path: Where the string goes.
    /// - Returns: The field.
    public static func string(_ name: String, _ path: any WritableKeyPath<Root, String> & Sendable) -> Self {
        Self(name: name, kind: .string) { root, _, value in
            if case .string(let text) = value { root[keyPath: path] = text }
        }
    }
}
