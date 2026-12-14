// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A map with the files it names.
///
/// ``AssetLoader/map(at:)`` makes one. The lists are in the order in which the map first names each file.
///
/// ```swift
/// for image in scene.images { upload(image) }
/// ```
public struct LoadedMap: Equatable, Sendable {
    /// The map.
    public let map: BSPFile

    /// Every material of the game's scripts.
    public let materials: MaterialLibrary

    /// The images of the map's materials.
    ///
    /// Some have no value, because tools' materials have no image.
    public let images: [LoadedAsset<ImageData>]

    /// The models that entities name.
    public let models: [LoadedAsset<ModelLevels>]

    /// The sounds that entities name.
    public let sounds: [LoadedAsset<SoundSample>]
}

/// The names of the files that a map needs, each once.
///
/// ``AssetLoader/map(at:)`` works them out from the map before it loads them.
struct MapFileNames: Equatable, Sendable {
    /// The images of the map's materials.
    let images: [String]

    /// The models that entities name.
    let models: [String]

    /// The sounds that entities name.
    let sounds: [String]

    /// Collects the names.
    ///
    /// - Parameters:
    ///   - map: The map.
    ///   - materials: The materials of the game's scripts.
    init(map: BSPFile, materials: MaterialLibrary) {
        images =
            map.materials.flatMap { material -> [String] in
                // A name without a definition is that of an image (the end of `R_FindShader`).
                guard let definition = materials.definition(named: material.name) else {
                    return [GamePath.adding(defaultExtension: ".tga", to: material.name)]
                }
                return definition.isUsable ? definition.imagePaths : []
            }.withoutRepeats
        // A model that starts with `*` is a part of the map itself.
        models =
            map.entities.flatMap { entity in [entity["model"], entity["model2"]].compactMap(\.self) }
            .filter { !$0.isEmpty && !$0.hasPrefix("*") }.withoutRepeats
        // A sound that starts with `*` depends on the player's model (`SP_target_speaker`, `g_target.c`).
        sounds =
            map.entities.compactMap { $0["noise"] }.filter { !$0.isEmpty && !$0.hasPrefix("*") }
            .map { $0.contains(".wav") ? $0 : $0 + ".wav" }.withoutRepeats
    }
}

extension MaterialDefinition {
    /// The names of the image files that the material draws with, in the order of the script.
    ///
    /// - Complexity: O(*n*), where *n* is the number of images.
    var imagePaths: [String] {
        let images = stages.flatMap(\.images) + (sky?.outerBox ?? []) + (sky?.innerBox ?? [])
        return images.compactMap { image in
            if case .file(let path) = image.source, !path.hasPrefix("*") { path } else { nil }
        }
    }
}

extension [String] {
    /// The elements without those that occur earlier in the array.
    ///
    /// - Complexity: O(*n*), where *n* is the length of the array.
    fileprivate var withoutRepeats: [String] {
        var seen: Set<String> = []
        return filter { seen.insert($0).inserted }
    }
}
