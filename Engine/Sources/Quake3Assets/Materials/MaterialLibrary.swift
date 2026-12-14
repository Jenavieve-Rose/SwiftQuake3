// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Every material that a game's scripts define (`ScanAndLoadShaderFiles`, `FindShaderInShaderText`, `tr_shader.c`).
///
/// All definitions are parsed when the library is made, and nothing changes afterwards. A name that isn't in it
/// is not a mistake: most surfaces are named after an image, and the renderer makes a plain material for them.
/// ``GameAssets/materials()`` makes one from the game's files.
///
/// ```swift
/// let library = MaterialLibrary(scripts: scripts) { files.fileExists(at: $0) }
/// let sky = library.definition(named: "textures/skies/tim_hell")
/// ```
public struct MaterialLibrary: Equatable, Sendable {
    /// The definitions by their names in lower case.
    private let definitions: [String: MaterialDefinition]

    /// Parses scripts.
    ///
    /// When two define the same name, id's order decides: the first definition of each file but the last, by the
    /// order of the files, and then all others, from the last file to the first.
    ///
    /// - Parameters:
    ///   - scripts: The files in the order of the file system's list.
    ///   - imageExists: Returns whether an image of a name can be loaded. Called several times for some names.
    public init(scripts: [MaterialScript], imageExists: (String) -> Bool) {
        let text = MaterialScriptText(scripts)
        var definitions: [String: MaterialDefinition] = [:]
        withoutActuallyEscaping(imageExists) { imageExists in
            for (label, tokenizer) in Self.labels(in: text) {
                let key = label.lowercasedASCII
                // Names lose everything from the first dot on before they are looked up.
                guard definitions[key] == nil, !key.contains(".") else { continue }
                var parser = MaterialParser(
                    name: label, reader: MaterialReader(text, at: tokenizer), imageExists: imageExists)
                definitions[key] = parser.parse()
            }
        }
        self.definitions = definitions
    }

    /// The names of all materials in lower case, sorted.
    ///
    /// - Complexity: O(*n* log *n*), where *n* is the number of materials.
    public var names: [String] { definitions.keys.sorted() }

    /// Returns a material.
    ///
    /// ```swift
    /// let glass = library.definition(named: "textures/base_wall/glass01.tga")
    /// ```
    ///
    /// - Parameter name: The material's name. Case is ignored, and so is everything from the first dot on.
    /// - Returns: The definition, or `nil` when no script has one.
    public func definition(named name: String) -> MaterialDefinition? {
        definitions[String(gameBytes: name.lowercasedASCII.gameBytes.prefix { $0 != UInt8(ascii: ".") })]
    }

    /// Returns every label of the scripts in the order in which they are searched.
    ///
    /// - Parameter text: The scripts.
    /// - Returns: The labels, each with a tokenizer that stands behind it.
    private static func labels(in text: MaterialScriptText) -> [(label: String, tokenizer: ScriptTokenizer)] {
        let whole = ScriptTokenizer(bytes: text.bytes)
        var labels: [(String, ScriptTokenizer)] = []
        // id's table of labels stops after a file's first one, because it compares with the wrong file's start.
        for start in text.fileStarts.dropLast() {
            var tokenizer = whole.moved(to: start)
            if let label = tokenizer.next(), !label.isEmpty { labels.append((label, tokenizer)) }
        }
        var tokenizer = whole
        while let label = tokenizer.next(), !label.isEmpty {
            labels.append((label, tokenizer))
            tokenizer.skipBracedSection()
        }
        return labels
    }
}
