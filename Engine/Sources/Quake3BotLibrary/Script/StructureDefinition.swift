// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_struct.h (`structdef_t`, `fielddef_t`, `FT_*`, `MAX_STRINGFIELD`)

/// The fields a `{ name value … }` block of a bot file may set in a Swift value (`structdef_t`, `l_struct.h`).
///
/// id described a C structure by the offsets and types of its fields; the port describes a Swift value by a
/// ``StructureField`` for each name, which reads the value and stores it through a key path.
/// ``PrecompilerSource/readStructure(_:into:)`` reads a block with it.
///
/// ```swift
/// let definition = StructureDefinition<ItemRecord>(fields: [
///     .string("name", \.name),
///     .integer("index", \.index),
///     .floats("mins", \.mins, count: 3),
/// ])
/// var item = ItemRecord()
/// guard source.readStructure(definition, into: &item) else { return }
/// ```
public struct StructureDefinition<Root>: Sendable {
    /// The fields, found by name in order.
    public var fields: [StructureField<Root>]

    /// Creates a definition.
    ///
    /// - Parameter fields: The fields.
    public init(fields: [StructureField<Root>]) { self.fields = fields }

    /// Returns the first field with a name, compared case-sensitively, or `nil` (`FindField`).
    ///
    /// - Parameter name: The name.
    /// - Returns: The field.
    func field(named name: String) -> StructureField<Root>? { fields.first { $0.name == name } }
}

/// A field of a ``StructureDefinition``: its name, the kind of value it takes, and where the value goes
/// (`fielddef_t`, `l_struct.h`).
///
/// The convenience constructors cover the kinds id's files use; the memberwise one takes a closure for anything
/// else.
public struct StructureField<Root>: Sendable {
    /// The kind of value a field takes (`FT_CHAR` … `FT_STRUCT`).
    public enum Kind: Sendable, Equatable {
        /// A character: a literal or a number from -128 to 127, or 0 to 255 unsigned (`FT_CHAR`).
        case character

        /// A whole number from -32,768 to 32,767, or 0 to 65,535 unsigned (`FT_INT`).
        case integer

        /// A number, stored as a `float` (`FT_FLOAT`).
        case float

        /// A string of at most 79 bytes (`FT_STRING`).
        case string

        /// A block of fields of its own (`FT_STRUCT`).
        case structure
    }

    /// A value read for a field, before it is stored.
    public enum Value: Sendable, Equatable {
        /// A character's or whole number's value, cut to the field's size as id's store did.
        case integer(Int32)

        /// A floating-point value.
        case float(Float)

        /// A string's text, without quotes.
        case string(String)
    }

    /// The field's name in the file.
    public var name: String

    /// The kind of value it takes.
    public var kind: Kind

    /// A Boolean value that indicates whether a number may not be negative (`FT_UNSIGNED`).
    public var isUnsigned = false

    /// The smallest and largest value allowed, or `nil` for the kind's own limits (`FT_BOUNDED`, `floatmin`,
    /// `floatmax`).
    public var bounds: (minimum: Float, maximum: Float)?

    /// The most values the field takes in braces, or `nil` for a field of one value (`FT_ARRAY`, `maxarray`).
    public var arrayLength: Int?

    /// Stores a value read for the field: called with the value being filled, the element's index in an array
    /// (0 for a field of one value) and the value.
    let store: @Sendable (inout Root, Int, Value) -> Void

    /// The reader of a ``Kind/structure`` field's block, which stores what it reads.
    ///
    /// It is called with the source, the value being filled and the element's index. The block's own result is
    /// ignored, as id ignored it.
    var readStructure: (@Sendable (inout PrecompilerSource, inout Root, Int) -> Void)?

    /// Creates a field of a character, number or string that stores its values with a closure.
    ///
    /// - Parameters:
    ///   - name: The field's name.
    ///   - kind: The kind of value; not ``Kind/structure``.
    ///   - isUnsigned: Whether a number may not be negative.
    ///   - bounds: The smallest and largest value allowed, or `nil`.
    ///   - arrayLength: The most values in braces, or `nil` for one value.
    ///   - store: Called with the value being filled, the element's index and the value read.
    public init(
        name: String, kind: Kind, isUnsigned: Bool = false, bounds: (minimum: Float, maximum: Float)? = nil,
        arrayLength: Int? = nil, store: @escaping @Sendable (inout Root, Int, Value) -> Void
    ) {
        self.name = name
        self.kind = kind
        self.isUnsigned = isUnsigned
        self.bounds = bounds
        self.arrayLength = arrayLength
        self.store = store
        readStructure = nil
    }

    /// Creates a field that is a block of its own fields.
    ///
    /// - Parameters:
    ///   - name: The field's name.
    ///   - path: Where the block's value is.
    ///   - definition: The block's fields.
    /// - Returns: The field.
    public static func structure<Nested>(
        _ name: String, _ path: any WritableKeyPath<Root, Nested> & Sendable, definition: StructureDefinition<Nested>
    ) -> Self {
        var field = Self(name: name, kind: .structure) { _, _, _ in }
        field.readStructure = { source, root, _ in _ = source.readStructure(definition, into: &root[keyPath: path]) }
        return field
    }
}
