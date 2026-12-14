// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The reason a material isn't usable, which its last warning explains.
///
/// ``MaterialParser`` throws it where id's functions return `qfalse`, and catches it itself.
struct UnusableMaterial: Error {}

/// A reader of one material's words, which collects the warnings.
///
/// Most directives take their values from the rest of the line, so ``next()`` stays on it.
/// ``MaterialParser`` reads everything through one.
struct MaterialReader {
    /// All scripts, to look up where a word is.
    private let text: MaterialScriptText

    /// The tokenizer, which stands in the material's definition.
    private var tokenizer: ScriptTokenizer

    /// The position of the last byte of the last word read.
    private var lastPosition: Int

    /// The warnings so far.
    private(set) var warnings: [MaterialWarning] = []

    /// Creates a reader.
    ///
    /// - Parameters:
    ///   - text: All scripts.
    ///   - tokenizer: A tokenizer over the same text, behind the material's name.
    init(_ text: MaterialScriptText, at tokenizer: ScriptTokenizer) {
        self.text = text
        self.tokenizer = tokenizer
        lastPosition = max((tokenizer.offset ?? text.bytes.count) - 1, 0)
    }

    /// Returns the next word of the line.
    ///
    /// - Returns: The word, or `nil` when the line has no more or the word is an empty pair of quotes.
    mutating func next() -> String? { next(allowingLineBreaks: false) }

    /// Returns the next word, on whatever line it is.
    ///
    /// - Returns: The word, or `nil` at the end of the scripts or for an empty pair of quotes.
    mutating func nextOnAnyLine() -> String? { next(allowingLineBreaks: true) }

    /// Returns the next word of the line as a number.
    ///
    /// - Parameter warning: What to warn of when there is no word.
    /// - Returns: The number, 0 for a word that isn't one, or `nil` when the line has no more words.
    mutating func number(orWarn warning: String) -> Float? {
        guard let word = next() else {
            warn(warning)
            return nil
        }
        return word.floatPrefix
    }

    /// Reads numbers in brackets (`ParseVector`).
    ///
    /// The brackets need spaces round them.
    ///
    /// - Parameters:
    ///   - vector: Set to the numbers, as far as they go.
    ///   - name: The material's name, for warnings.
    /// - Returns: `true` if both brackets and all three numbers were there; otherwise, `false`.
    mutating func readVector(into vector: inout Vector3, for name: String) -> Bool {
        guard next() == "(" else {
            warn("WARNING: missing parenthesis in shader '\(name)'")
            return false
        }
        for index in 0..<3 {
            guard let value = number(orWarn: "WARNING: missing vector element in shader '\(name)'") else {
                return false
            }
            vector[index] = value
        }
        guard next() == ")" else {
            warn("WARNING: missing parenthesis in shader '\(name)'")
            return false
        }
        return true
    }

    /// Reads a wave (`ParseWaveForm`).
    ///
    /// - Parameters:
    ///   - wave: Set to the values, as far as they go. The rest keep theirs.
    ///   - name: The material's name, for warnings.
    mutating func readWave(into wave: inout MaterialWave, for name: String) {
        guard let function = next() else {
            warn("WARNING: missing waveform parm in shader '\(name)'")
            return
        }
        wave.function = waveFunction(named: function, for: name)
        let paths = [\MaterialWave.base, \.amplitude, \.phase, \.frequency]
        _ = readNumbers(into: &wave, paths, orWarn: "WARNING: missing waveform parm in shader '\(name)'")
    }

    /// Reads a row of numbers into parts of a value, until the line ends.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - paths: The parts, in the order of the numbers.
    ///   - warning: What to warn of when there are too few.
    /// - Returns: `true` if every part was set; otherwise, `false`.
    mutating func readNumbers<Value>(
        into value: inout Value, _ paths: [WritableKeyPath<Value, Float>], orWarn warning: String
    ) -> Bool {
        for path in paths {
            guard let number = number(orWarn: warning) else { return false }
            value[keyPath: path] = number
        }
        return true
    }

    /// Returns the wave shape of a name (`NameToGenFunc`).
    ///
    /// - Parameters:
    ///   - word: The shape's name.
    ///   - name: The material's name, for warnings.
    /// - Returns: The shape, which is a sine, with a warning, for an unknown name.
    mutating func waveFunction(named word: String, for name: String) -> MaterialWave.Function {
        switch word.lowercasedASCII {
        case "sin": return .sine
        case "square": return .square
        case "triangle": return .triangle
        case "sawtooth": return .sawtooth
        case "inversesawtooth": return .inverseSawtooth
        case "noise": return .noise
        default:
            warn("WARNING: invalid genfunc name '\(word)' in shader '\(name)'")
            return .sine
        }
    }

    /// Skips the rest of the line.
    mutating func skipRestOfLine() { tokenizer.skipRestOfLine() }

    /// Adds a warning at the place of the last word read.
    ///
    /// - Parameter message: What is wrong, in id's words.
    mutating func warn(_ message: String) {
        let place = text.place(of: lastPosition)
        warnings.append(MaterialWarning(message: message, file: place.file, line: place.line))
    }

    /// Reads from other text for a while, with warnings still placed where the reader stands now.
    ///
    /// - Parameters:
    ///   - words: The text.
    ///   - body: Called with the reader at the start of `words`.
    /// - Returns: What `body` returns.
    mutating func reading<Result>(_ words: String, _ body: (inout MaterialReader) -> Result) -> Result {
        let (kept, keptPosition) = (tokenizer, lastPosition)
        tokenizer = ScriptTokenizer(words)
        isDetached = true
        defer { (tokenizer, lastPosition, isDetached) = (kept, keptPosition, false) }
        return body(&self)
    }

    /// A Boolean value that indicates whether ``tokenizer`` is reading text from elsewhere, whose positions mean
    /// nothing in ``text``.
    private var isDetached = false

    /// Returns the next word and remembers its place.
    ///
    /// - Parameter allowingLineBreaks: `false` to look only on the current line.
    /// - Returns: The word, or `nil` when there is none or it is empty.
    private mutating func next(allowingLineBreaks: Bool) -> String? {
        guard let word = tokenizer.next(allowingLineBreaks: allowingLineBreaks), !word.isEmpty else { return nil }
        if !isDetached { lastPosition = max((tokenizer.offset ?? text.bytes.count) - 1, 0) }
        return word
    }
}
