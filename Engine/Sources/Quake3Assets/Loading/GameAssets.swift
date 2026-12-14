// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3FileSystem
import Quake3Foundation

/// The game's files as decoded values.
///
/// It puts the file system and the decoders together, with id's rules for names: which other file stands in for a
/// missing one, and which endings are added. It keeps nothing, so each call reads the file again, and any number
/// of tasks can use one at once. ``AssetLoader`` loads many files with one.
///
/// ```swift
/// let assets = GameAssets(files: files)
/// let map = try assets.map(at: "maps/q3dm1.bsp")
/// ```
public struct GameAssets: Sendable {
    /// The most material scripts that are read (`MAX_SHADER_FILES`, `tr_shader.c`).
    private static let maximumScriptCount = 4096

    /// The files.
    public let files: GameFileSystem

    /// Creates a decoder of a game's files.
    ///
    /// - Parameter files: The files.
    public init(files: GameFileSystem) { self.files = files }

    /// Loads an image (`R_LoadImage`, `tr_image.c`).
    ///
    /// A name that ends in `.tga` also finds the JPEG of the same name. Names with another ending than `.tga` or
    /// `.jpg`, and names shorter than five characters, find nothing.
    ///
    /// ```swift
    /// let image = assets.image(at: "textures/base_wall/concrete.tga").value
    /// ```
    ///
    /// - Parameter path: The image's name.
    /// - Returns: The image, or the reason why there is none.
    public func image(at path: String) -> LoadedAsset<ImageData> {
        for candidate in Self.imageFiles(for: path) {
            let asset = load(path, from: candidate) { contents throws(MalformedDataError) in
                guard candidate.lowercasedASCII.hasSuffix(".tga") else {
                    return (try JPEGImage(contents: contents, file: candidate).image, [])
                }
                let targa = try TargaImage(contents: contents, file: candidate)
                let warning = "WARNING: '\(candidate)' TGA file header declares top-down image, ignoring"
                return (targa.image, targa.isMarkedTopDown ? [warning] : [])
            }
            if asset.value != nil || !asset.warnings.isEmpty { return asset }
        }
        return LoadedAsset(path: path, value: nil)
    }

    /// Returns `true` if there is a file for an image's name, or the renderer makes the image itself; otherwise,
    /// `false`.
    ///
    /// ```swift
    /// let library = MaterialLibrary(scripts: scripts, imageExists: assets.imageExists)
    /// ```
    ///
    /// - Parameter path: The image's name, as for ``image(at:)``.
    /// - Returns: `true` if the image can be asked for; otherwise, `false`.
    public func imageExists(at path: String) -> Bool {
        MaterialImage.builtInNames.contains(path) || Self.imageFiles(for: path).contains { files.fileExists(at: $0) }
    }

    /// Loads a model with its less detailed versions (`RE_RegisterModel`, `tr_model.c`).
    ///
    /// A version that is missing or damaged is left out, and the ones after it move up.
    ///
    /// ```swift
    /// let shotgun = assets.model(at: "models/weapons2/shotgun/shotgun.md3").value
    /// ```
    ///
    /// - Parameter path: The model's path.
    /// - Returns: The versions, or the reason why there are none.
    public func model(at path: String) -> LoadedAsset<ModelLevels> {
        var models: [MD3Model] = []
        var warnings: [String] = []
        for level in 0..<ModelLevels.maximumCount {
            let file = ModelLevels.path(ofLevel: level, of: path)
            let asset = load(path, from: file) { contents throws(MalformedDataError) in
                (try MD3Model(contents: contents, file: file), [])
            }
            warnings += asset.warnings
            if let model = asset.value { models.append(model) } else if level == 0 { break }
        }
        return LoadedAsset(path: path, value: models.isEmpty ? nil : ModelLevels(models: models), warnings: warnings)
    }

    /// Loads a skin.
    ///
    /// ```swift
    /// let red = assets.skin(at: "models/players/sarge/head_red.skin").value
    /// ```
    ///
    /// - Parameter path: The skin's path.
    /// - Returns: The skin, or no value when there is no file.
    public func skin(at path: String) -> LoadedAsset<SkinFile> {
        load(path, from: path) { contents in (SkinFile(text: contents), []) }
    }

    /// Loads a sound.
    ///
    /// ```swift
    /// let respawn = assets.sound(at: "sound/items/respawn1.wav").value
    /// ```
    ///
    /// - Parameter path: The sound's path.
    /// - Returns: The sound, or the reason why there is none.
    public func sound(at path: String) -> LoadedAsset<SoundSample> {
        load(path, from: path) { contents throws(MalformedDataError) in
            (try SoundSample(contents: contents, file: path), [])
        }
    }

    /// Loads a font (`RE_RegisterFont`, `tr_font.c`).
    ///
    /// ```swift
    /// let font = assets.font(ofSize: 24).value
    /// ```
    ///
    /// - Parameter size: The font's size in points. 0 or less means 12.
    /// - Returns: The font, or the reason why there is none.
    public func font(ofSize size: Int) -> LoadedAsset<FontAtlas> {
        let path = "fonts/fontImage_\(size <= 0 ? 12 : size).dat"
        return load(path, from: path) { contents throws(MalformedDataError) in
            (try FontAtlas(contents: contents, file: path), [])
        }
    }

    /// Loads a map.
    ///
    /// ```swift
    /// let map = try assets.map(at: "maps/q3dm1.bsp")
    /// ```
    ///
    /// - Parameter path: The map's path.
    /// - Returns: The map.
    /// - Throws: `EngineError.drop(_:)` when there is no such map or it is damaged, because nothing can stand in
    ///   for it.
    public func map(at path: String) throws(EngineError) -> BSPFile {
        let contents = try mapContents(at: path)
        do { return try BSPFile(contents: contents, file: path) } catch { throw .drop("\(error)") }
    }

    /// Reads a map's file.
    ///
    /// - Parameter path: The map's path.
    /// - Returns: The contents.
    /// - Throws: `EngineError.drop(_:)` when there is no such map or its archive is damaged.
    func mapContents(at path: String) throws(EngineError) -> [UInt8] {
        do {
            if let contents = try files.contents(of: path) { return contents }
        } catch { throw .drop("\(error)") }
        throw .drop("Couldn't load \(path)")
    }

    /// Loads every material that the game's scripts define (`ScanAndLoadShaderFiles`, `tr_shader.c`).
    ///
    /// ```swift
    /// let library = try assets.materials()
    /// ```
    ///
    /// - Returns: The materials, none when there are no scripts.
    /// - Throws: `EngineError.drop(_:)` when a script can't be read.
    public func materials() throws(EngineError) -> MaterialLibrary {
        var scripts: [MaterialScript] = []
        for name in files.listFiles(in: "scripts", extension: ".shader").prefix(Self.maximumScriptCount) {
            let path = "scripts/\(name)"
            guard let contents = try? files.contents(of: path) else { throw .drop("Couldn't load \(path)") }
            scripts.append(MaterialScript(path: path, contents: contents))
        }
        return MaterialLibrary(scripts: scripts, imageExists: imageExists)
    }

    /// Reads and decodes a file.
    ///
    /// - Parameters:
    ///   - path: The name that was asked for.
    ///   - file: The path of the file to read.
    ///   - decode: Returns the value and the warnings for the file's contents.
    /// - Returns: The result.
    private func load<Value>(
        _ path: String, from file: String,
        _ decode: ([UInt8]) throws(MalformedDataError) -> (value: Value, warnings: [String])
    ) -> LoadedAsset<Value> {
        do {
            guard let contents = try files.contents(of: file) else { return LoadedAsset(path: path, value: nil) }
            let (value, warnings) = try decode(contents)
            return LoadedAsset(path: path, value: value, warnings: warnings)
        } catch {
            return LoadedAsset(path: path, value: nil, warnings: ["\(error)"])
        }
    }

    /// Returns the files that an image's name can mean, in the order they are tried.
    ///
    /// - Parameter path: The image's name.
    /// - Returns: The paths, at most two.
    private static func imageFiles(for path: String) -> [String] {
        let bytes = path.gameBytes
        guard bytes.count >= 5 else { return [] }
        switch String(gameBytes: bytes.suffix(4)).lowercasedASCII {
        case ".tga": return [path, String(gameBytes: bytes.dropLast(3)) + "jpg"]
        case ".jpg": return [path]
        default: return []
        }
    }
}
