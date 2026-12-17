// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_weight.c (`ReadValue`, `ReadFuzzyWeight`, `ReadFuzzySeperators_r`, `ReadWeightConfig`)

extension WeightConfiguration {
    /// Returns the configuration a weight file holds, or `nil` at its first mistake (`ReadWeightConfig`).
    ///
    /// A weight file is a list of `weight "<name>" { switch(<slot>) { case <count>: ... default: ... } }` or
    /// `weight "<name>" { return <weight>; }` entries, braces around a weight's body optional; a weight is a number
    /// or `balance(<weight>, <minimum>, <maximum>)`. A switch without a default gets one with the weight 0 and a
    /// warning. After 128 weights the rest of the file is left with a warning.
    ///
    /// ```swift
    /// let (configuration, messages) = WeightConfiguration.read("bots/sarge_i.c", from: source)
    /// ```
    ///
    /// - Parameters:
    ///   - file: The file's name below `botfiles`, which the configuration keeps.
    ///   - source: The file, opened by the library's precompiler.
    /// - Returns: The configuration, and the precompiler's messages in the order id printed them.
    static func read(
        _ file: String, from source: PrecompilerSource
    ) -> (configuration: WeightConfiguration?, messages: [ScriptMessage]) {
        var source = source
        var configuration = WeightConfiguration(file: file)
        let isRead = configuration.readWeights(from: &source)
        return (isRead ? configuration : nil, source.takeMessages())
    }

    /// Reads every weight of the file.
    ///
    /// - Parameter source: The file.
    /// - Returns: `true` if the file was read to its end, or to its 129th weight, without a mistake.
    private mutating func readWeights(from source: inout PrecompilerSource) -> Bool {
        var token = ScriptToken()
        while source.readToken(into: &token) {
            guard token.text == "weight" else {
                source.error("invalid name \(token.text)\n")
                return false
            }
            guard weights.count < Self.maximumWeightCount else {
                source.warning("too many fuzzy weights\n")
                break
            }
            guard source.expectToken(of: .string, subtype: 0, into: &token) else { return false }
            let name = token.text.withoutDoubleQuotes
            guard source.expectAnyToken(into: &token) else { return false }
            let isBraced = token.text == "{"
            if isBraced, !source.expectAnyToken(into: &token) { return false }
            let first: Int
            if token.text == "switch" {
                guard let position = readSwitch(from: &source) else { return false }
                first = position
            } else if token.text == "return" {
                var separator = FuzzySeparator(slot: 0, value: Self.defaultValue)
                guard Self.readWeight(into: &separator, from: &source) else { return false }
                first = separators.count
                separators.append(separator)
            } else {
                source.error("invalid name \(token.text)\n")
                return false
            }
            if isBraced, !source.expectToken("}") { return false }
            weights.append(FuzzyWeight(name: name, first: first))
        }
        return true
    }

    /// Reads a switch after its `switch` word and returns the position of its first case
    /// (`ReadFuzzySeperators_r`).
    ///
    /// The cases are added to ``separators`` in the order they are read, so a nested switch's cases come after
    /// the case that holds it and before the next case.
    ///
    /// - Parameter source: The file.
    /// - Returns: The position, or `nil` at a mistake.
    private mutating func readSwitch(from source: inout PrecompilerSource) -> Int? {
        var token = ScriptToken()
        guard source.expectToken("("),
            source.expectToken(of: .number, subtype: NumberFlags.integer.rawValue, into: &token)
        else { return nil }
        let slot = Int32(bitPattern: token.integerValue)
        guard source.expectToken(")"), source.expectToken("{"), source.expectAnyToken(into: &token) else { return nil }
        var first: Int?
        var last: Int?
        var hasDefault = false
        repeat {
            let isDefault = token.text == "default"
            guard isDefault || token.text == "case" else {
                source.error("invalid name \(token.text)\n")
                return nil
            }
            let position = separators.count
            separators.append(FuzzySeparator(slot: slot, value: Self.defaultValue))
            if let last { separators[last].next = position } else { first = position }
            last = position
            if isDefault {
                guard !hasDefault else {
                    source.error("switch already has a default\n")
                    return nil
                }
                hasDefault = true
            } else {
                guard source.expectToken(of: .number, subtype: NumberFlags.integer.rawValue, into: &token) else {
                    return nil
                }
                separators[position].value = Int32(bitPattern: token.integerValue)
            }
            guard readCase(at: position, from: &source) else { return nil }
            guard source.expectAnyToken(into: &token) else { return nil }
        } while token.text != "}"
        if !hasDefault {
            source.warning("switch without default\n")
            let position = separators.count
            separators.append(FuzzySeparator(slot: slot, value: Self.defaultValue))
            if let last { separators[last].next = position } else { first = position }
        }
        return first
    }

    /// Reads the body of a case after its count: a colon, then a weight or a nested switch, braces optional.
    ///
    /// - Parameters:
    ///   - position: The case's position in ``separators``.
    ///   - source: The file.
    /// - Returns: `true` if it was read without a mistake.
    private mutating func readCase(at position: Int, from source: inout PrecompilerSource) -> Bool {
        var token = ScriptToken()
        guard source.expectToken(":"), source.expectAnyToken(into: &token) else { return false }
        let isBraced = token.text == "{"
        if isBraced, !source.expectAnyToken(into: &token) { return false }
        if token.text == "return" {
            guard Self.readWeight(into: &separators[position], from: &source) else { return false }
        } else if token.text == "switch" {
            guard let child = readSwitch(from: &source) else { return false }
            separators[position].child = child
        } else {
            source.error("invalid name \(token.text)\n")
            return false
        }
        return !isBraced || source.expectToken("}")
    }

    /// Reads a weight after `return`: a number or `balance(weight, minimum, maximum)`, then a semicolon
    /// (`ReadFuzzyWeight`).
    ///
    /// - Parameters:
    ///   - separator: The case that gets the weight.
    ///   - source: The file.
    /// - Returns: `true` if it was read without a mistake.
    private static func readWeight(into separator: inout FuzzySeparator, from source: inout PrecompilerSource) -> Bool {
        if source.checkToken("balance") {
            separator.isBalance = true
            guard source.expectToken("("), let weight = readValue(from: &source), source.expectToken(","),
                let minimum = readValue(from: &source), source.expectToken(","),
                let maximum = readValue(from: &source), source.expectToken(")")
            else { return false }
            (separator.weight, separator.minimumWeight, separator.maximumWeight) = (weight, minimum, maximum)
        } else {
            separator.isBalance = false
            guard let weight = readValue(from: &source) else { return false }
            (separator.weight, separator.minimumWeight, separator.maximumWeight) = (weight, weight, weight)
        }
        return source.expectToken(";")
    }

    /// Reads a number, returning the number after a minus sign as it is, with a warning, as id's reader does
    /// (`ReadValue`).
    ///
    /// - Parameter source: The file.
    /// - Returns: The number, or `nil` at a mistake.
    private static func readValue(from source: inout PrecompilerSource) -> Float? {
        var token = ScriptToken()
        guard source.expectAnyToken(into: &token) else { return nil }
        if token.text == "-" {
            source.warning("negative value set to zero\n")
            guard source.expectToken(of: .number, subtype: 0, into: &token) else { return nil }
        }
        guard token.kind == .number else {
            source.error("invalid return value \(token.text)\n")
            return nil
        }
        return Float(token.floatValue)
    }
}
