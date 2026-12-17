// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_bspq3.c (`AAS_ParseBSPEntities`, `AAS_FreeBSPEntities`, `AAS_LoadBSPFile`,
// `AAS_NextBSPEntity`, `AAS_BSPEntityInRange`, `AAS_ValueForBSPEpairKey`, `AAS_VectorForBSPEpairKey`,
// `AAS_FloatForBSPEpairKey`, `AAS_IntForBSPEpairKey`), botlib/l_script.c (`StripDoubleQuotes`)

public import Quake3Foundation

/// The map's entities as the bot library reads them from the map's entity text (`bspworld`, `be_aas_bspq3.c`).
///
/// The library reads the text the server gives it (`BSPEntityData`) when it loads a map, with its own script
/// reader, and keeps each entity's keys and values. Entities are numbered from 1, the world first; 0 is no
/// entity. A key given twice in one entity has the last value given, because id's list put each new pair first.
/// A mistake in the text leaves no entities at all, as in id's code, after the reader's error.
///
/// ```swift
/// var entity = world.bspEntities.next(after: 0)
/// while entity != 0 {
///     if world.bspEntities.value(forKey: "classname", in: entity, engine: engine) == "func_door" { addDoor(entity) }
///     entity = world.bspEntities.next(after: entity)
/// }
/// ```
public struct BSPEntities: Sendable {
    /// The most entities the library keeps, the unused 0 among them (`MAX_BSPENTITIES`).
    static let capacity = 2048

    /// The most bytes, its terminating zero among them, of a value read as a number or vector (`MAX_EPAIRKEY`).
    public static let valueCapacity = 128

    /// Each entity's pairs of key and value in the order the text gives them, entity 0 empty (`entities`).
    private var pairs: [[(key: String, value: String)]] = []

    /// Creates a list without entities, as before a map is loaded.
    public init() {}

    /// Reads a map's entities from its entity text (`AAS_LoadBSPFile`, `AAS_ParseBSPEntities`).
    ///
    /// Errors of the script reader, and of the entities' form, go to `engine` as the reader's messages do.
    ///
    /// ```swift
    /// let entities = BSPEntities(text: engine.entityText, engine: engine)
    /// ```
    ///
    /// - Parameters:
    ///   - text: The entity text, `{ "key" "value" … }` for each entity, the world first.
    ///   - engine: Where errors are printed.
    public init(text: String, engine: some BotLibraryImport) {
        var lexer = ScriptLexer(memory: text.gameBytes, name: "entdata")
        lexer.flags = [.noStringWhitespace, .noStringEscapes]
        pairs = Self.parse(&lexer, engine: engine) ?? []
        Self.printMessages(of: &lexer, engine: engine)
    }

    /// Returns the entities a script holds, or `nil` after an error (`AAS_ParseBSPEntities`).
    ///
    /// - Parameters:
    ///   - lexer: The script, read with id's flags for entities.
    ///   - engine: Where the reader's messages and the message for too many entities are printed.
    /// - Returns: Each entity's pairs, entity 0 empty, or `nil` when the text is not entities.
    private static func parse(
        _ lexer: inout ScriptLexer, engine: some BotLibraryImport
    ) -> [[(key: String, value: String)]]? {
        var token = ScriptToken()
        var entities: [[(key: String, value: String)]] = [[]]
        func read() -> Bool {
            defer { printMessages(of: &lexer, engine: engine) }
            return lexer.readToken(into: &token)
        }
        while read() {
            guard token.text == "{" else { return failure("invalid \(token.text)\n", in: &lexer) }
            guard entities.count < capacity else {
                engine.print(.message, "too many entities in BSP file\n")
                break
            }
            var entity: [(key: String, value: String)] = []
            while read() {
                if token.text == "}" { break }
                guard token.kind == .string else { return failure("invalid \(token.text)\n", in: &lexer) }
                let key = strippingDoubleQuotes(token.text)
                let isString = lexer.expectToken(of: .string, subtype: 0, into: &token)
                printMessages(of: &lexer, engine: engine)
                guard isString else { return nil }
                entity.append((key, strippingDoubleQuotes(token.text)))
            }
            entities.append(entity)
            guard token.text == "}" else { return failure("missing }\n", in: &lexer) }
        }
        return entities
    }

    /// Records a script error and gives the result of a failed parse (`ScriptError`, then `AAS_FreeBSPEntities`).
    ///
    /// - Parameters:
    ///   - error: The error, as id formats it after the file and line.
    ///   - lexer: The script.
    /// - Returns: `nil`.
    private static func failure(_ error: String, in lexer: inout ScriptLexer) -> [[(key: String, value: String)]]? {
        lexer.error(error)
        return nil
    }

    /// Prints and removes the script reader's messages.
    ///
    /// - Parameters:
    ///   - lexer: The reader.
    ///   - engine: Where they are printed.
    private static func printMessages(of lexer: inout ScriptLexer, engine: some BotLibraryImport) {
        for message in lexer.takeMessages() { engine.print(message.kind, message.text) }
    }

    /// Returns a string token's text without its quotes (`StripDoubleQuotes`, `l_script.c`).
    ///
    /// A leading double quote goes, then a trailing one.
    ///
    /// ```swift
    /// BSPEntities.strippingDoubleQuotes("\"origin\"")  // origin
    /// ```
    ///
    /// - Parameter text: The token's text.
    /// - Returns: The text without the quotes.
    static func strippingDoubleQuotes(_ text: String) -> String {
        var bytes = text.gameBytes
        let quote = UInt8(ascii: "\"")
        if bytes.first == quote { bytes.removeFirst() }
        if bytes.last == quote { bytes.removeLast() }
        return String(gameBytes: bytes)
    }

    /// The number of entities and one, for entity 0, once a map is loaded (`numentities`).
    public var count: Int { pairs.count }

    /// Returns the next entity's number (`AAS_NextBSPEntity`).
    ///
    /// - Parameter entity: An entity's number, or 0 for the first.
    /// - Returns: The next entity's number, or 0 after the last.
    public func next(after entity: Int32) -> Int32 {
        let next = Int(entity) + 1
        return next >= 1 && next < pairs.count ? Int32(next) : 0
    }

    /// Returns `true` if a number names an entity; otherwise prints that it doesn't and returns `false`
    /// (`AAS_BSPEntityInRange`).
    ///
    /// - Parameters:
    ///   - entity: The number.
    ///   - engine: Where the message is printed.
    /// - Returns: Whether the entity exists.
    public func isInRange(_ entity: Int32, engine: some BotLibraryImport) -> Bool {
        guard entity <= 0 || Int(entity) >= pairs.count else { return true }
        engine.print(.message, "bsp entity out of range\n")
        return false
    }

    /// Returns an entity's value for a key, cut to `capacity - 1` bytes (`AAS_ValueForBSPEpairKey`).
    ///
    /// ```swift
    /// let classname = entities.value(forKey: "classname", in: 1, engine: engine)  // "worldspawn"
    /// ```
    ///
    /// - Parameters:
    ///   - key: The key, compared exactly.
    ///   - entity: The entity's number.
    ///   - capacity: The size of id's buffer: the value keeps at most one byte fewer.
    ///   - engine: Where a number out of range is reported.
    /// - Returns: The value, or `nil` when the entity doesn't exist or has no such key.
    public func value(
        forKey key: String, in entity: Int32, capacity: Int = .max, engine: some BotLibraryImport
    ) -> String? {
        guard isInRange(entity, engine: engine) else { return nil }
        guard let pair = pairs[Int(entity)].last(where: { $0.key == key }) else { return nil }
        return String(gameBytes: Array(pair.value.gameBytes.prefix(max(0, capacity - 1))))
    }

    /// Returns an entity's value for a key read as three numbers (`AAS_VectorForBSPEpairKey`).
    ///
    /// The value is read as `sscanf` reads `"%lf %lf %lf"`: each number is decimal, may have white space before it,
    /// and is rounded from double to float; the reading stops at the first that isn't there, and the rest are 0.
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - entity: The entity's number.
    ///   - engine: Where a number out of range is reported.
    /// - Returns: The vector, or `nil` when there is no such value.
    public func vector(forKey key: String, in entity: Int32, engine: some BotLibraryImport) -> Vector3? {
        guard let text = value(forKey: key, in: entity, capacity: Self.valueCapacity, engine: engine) else {
            return nil
        }
        var scanner = DecimalScanner(bytes: text.gameBytes)
        var numbers: [Double] = []
        while numbers.count < 3, let number = scanner.next() { numbers.append(number) }
        numbers += Array(repeating: 0, count: 3 - numbers.count)
        return Vector3(Float(numbers[0]), Float(numbers[1]), Float(numbers[2]))
    }

    /// Returns an entity's value for a key read as `atof` reads it (`AAS_FloatForBSPEpairKey`).
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - entity: The entity's number.
    ///   - engine: Where a number out of range is reported.
    /// - Returns: The number, or `nil` when there is no such value.
    public func float(forKey key: String, in entity: Int32, engine: some BotLibraryImport) -> Float? {
        value(forKey: key, in: entity, capacity: Self.valueCapacity, engine: engine)?.floatPrefix
    }

    /// Returns an entity's value for a key read as `atoi` reads it (`AAS_IntForBSPEpairKey`).
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - entity: The entity's number.
    ///   - engine: Where a number out of range is reported.
    /// - Returns: The number, or `nil` when there is no such value.
    public func integer(forKey key: String, in entity: Int32, engine: some BotLibraryImport) -> Int32? {
        value(forKey: key, in: entity, capacity: Self.valueCapacity, engine: engine)?.integerPrefix
    }
}

/// A reader of decimal numbers one after another, as the `%lf` of `sscanf` reads them.
///
/// Each number may have white space and a sign before it, then digits with at most one point, then an exponent
/// whose digits follow it. Hexadecimal, `inf` and `nan`, which some C libraries read, are not numbers here.
///
/// ```swift
/// var scanner = DecimalScanner(bytes: Array("1 2.5e1".utf8))
/// scanner.next()  // 1
/// scanner.next()  // 25
/// ```
struct DecimalScanner {
    /// The text.
    private let bytes: [UInt8]

    /// The offset of the next byte to read.
    private var position = 0

    /// Creates a reader at the start of a text.
    ///
    /// - Parameter bytes: The text's bytes.
    init(bytes: [UInt8]) { self.bytes = bytes }

    /// Returns the byte at an offset from the next one, or 0 past the end.
    ///
    /// - Parameter offset: The offset.
    /// - Returns: The byte.
    private func peek(_ offset: Int = 0) -> UInt8 {
        position + offset < bytes.count ? bytes[position + offset] : 0
    }

    /// Returns the number of decimal digits from an offset on.
    ///
    /// - Parameter offset: The offset from the next byte.
    /// - Returns: How many digits follow in a row.
    private func digits(from offset: Int) -> Int {
        var count = 0
        while (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(peek(offset + count)) { count += 1 }
        return count
    }

    /// Returns the next number, or `nil` when the text has no number next.
    ///
    /// - Returns: The number.
    mutating func next() -> Double? {
        while peek() == 32 || (9...13).contains(peek()) { position += 1 }
        var length = peek() == UInt8(ascii: "+") || peek() == UInt8(ascii: "-") ? 1 : 0
        let whole = digits(from: length)
        length += whole
        var fraction = 0
        if peek(length) == UInt8(ascii: ".") {
            fraction = digits(from: length + 1)
            length += 1 + fraction
        }
        guard whole + fraction > 0 else { return nil }
        if peek(length) | 0x20 == UInt8(ascii: "e") {
            let sign = peek(length + 1) == UInt8(ascii: "+") || peek(length + 1) == UInt8(ascii: "-") ? 1 : 0
            let exponent = digits(from: length + 1 + sign)
            if exponent > 0 { length += 1 + sign + exponent }
        }
        let text = String(gameBytes: Array(bytes[position..<position + length]))
        position += length
        return Double(text)
    }
}
