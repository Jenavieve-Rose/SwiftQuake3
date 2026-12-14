// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// A loader of many files at once (design doc D-11).
///
/// Each file is decoded by a task of its own, and tasks share only the file system, which is safe for that. The
/// results are in the order of the list whichever task ends first, so loading in parallel and one by one give the
/// same values. A cancelled load stops before its next file.
///
/// ```swift
/// let loader = AssetLoader(assets: assets, isParallel: settings.isParallel)
/// let scene = try await loader.map(at: "maps/q3dm1.bsp")
/// ```
public struct AssetLoader: Sendable {
    /// The decoder of single files.
    public let assets: GameAssets

    /// A Boolean value that indicates whether files are loaded several at a time (`com_parallel`).
    public let isParallel: Bool

    /// The most files that are loaded at a time, at least 1.
    ///
    /// Each holds its decoded file, so the limit also keeps the memory in use small.
    public let maximumTaskCount: Int

    /// Creates a loader.
    ///
    /// - Parameters:
    ///   - assets: The decoder of single files.
    ///   - isParallel: `false` to load one file after the other.
    ///   - maximumTaskCount: The most files to load at a time. The default is the number of the Mac's cores.
    public init(
        assets: GameAssets, isParallel: Bool = true,
        maximumTaskCount: Int = ProcessInfo.processInfo.activeProcessorCount
    ) {
        self.assets = assets
        self.isParallel = isParallel
        self.maximumTaskCount = max(maximumTaskCount, 1)
    }

    /// Loads images.
    ///
    /// ```swift
    /// let images = try await loader.images(at: paths)
    /// ```
    ///
    /// - Parameter paths: The images' names.
    /// - Returns: The results in the order of `paths`.
    /// - Throws: `CancellationError` when the task is cancelled.
    public func images(at paths: [String]) async throws -> [LoadedAsset<ImageData>] {
        try await load(paths) { assets.image(at: $0) }
    }

    /// Loads models.
    ///
    /// ```swift
    /// let models = try await loader.models(at: paths)
    /// ```
    ///
    /// - Parameter paths: The models' paths.
    /// - Returns: The results in the order of `paths`.
    /// - Throws: `CancellationError` when the task is cancelled.
    public func models(at paths: [String]) async throws -> [LoadedAsset<ModelLevels>] {
        try await load(paths) { assets.model(at: $0) }
    }

    /// Loads sounds.
    ///
    /// ```swift
    /// let sounds = try await loader.sounds(at: paths)
    /// ```
    ///
    /// - Parameter paths: The sounds' paths.
    /// - Returns: The results in the order of `paths`.
    /// - Throws: `CancellationError` when the task is cancelled.
    public func sounds(at paths: [String]) async throws -> [LoadedAsset<SoundSample>] {
        try await load(paths) { assets.sound(at: $0) }
    }

    /// Loads a map and everything that it names itself.
    ///
    /// What the game adds, such as weapons and players, isn't known from the map.
    ///
    /// ```swift
    /// let scene = try await loader.map(at: "maps/q3dm1.bsp")
    /// ```
    ///
    /// - Parameter path: The map's path.
    /// - Returns: The map and its files.
    /// - Throws: `EngineError.drop(_:)` when the map or a script can't be loaded, and `CancellationError` when the
    ///   task is cancelled.
    public func map(at path: String) async throws -> LoadedMap {
        try Task.checkCancellation()
        let map: BSPFile
        let materials: MaterialLibrary
        if isParallel {
            // Read first, so that a missing map is the error even when a script is damaged as well.
            let contents = try assets.mapContents(at: path)
            let assets = assets
            async let library = assets.materials()
            do {
                map = try await BSPFile.decodingInParallel(contents: contents, file: path)
            } catch { throw EngineError.drop("\(error)") }
            materials = try await library
        } else {
            map = try assets.map(at: path)
            try Task.checkCancellation()
            materials = try assets.materials()
        }
        let names = MapFileNames(map: map, materials: materials)
        guard isParallel else {
            return LoadedMap(
                map: map, materials: materials, images: try await images(at: names.images),
                models: try await models(at: names.models), sounds: try await sounds(at: names.sounds))
        }
        async let images = images(at: names.images)
        async let models = models(at: names.models)
        async let sounds = sounds(at: names.sounds)
        return try await LoadedMap(map: map, materials: materials, images: images, models: models, sounds: sounds)
    }

    /// Loads files with a bounded number of tasks.
    ///
    /// - Parameters:
    ///   - paths: The files' paths.
    ///   - body: Loads one file.
    /// - Returns: The results in the order of `paths`.
    /// - Throws: `CancellationError` when the task is cancelled.
    func load<Value: Sendable>(
        _ paths: [String], _ body: @escaping @Sendable (String) -> Value
    ) async throws -> [Value] {
        guard isParallel else {
            return try paths.map { path in
                try Task.checkCancellation()
                return body(path)
            }
        }
        return try await withThrowingTaskGroup(of: (Int, Value).self) { group in
            var results = [Value?](repeating: nil, count: paths.count)
            for (index, path) in paths.enumerated() {
                if index >= maximumTaskCount, let (done, value) = try await group.next() { results[done] = value }
                try Task.checkCancellation()
                group.addTask {
                    try Task.checkCancellation()
                    return (index, body(path))
                }
            }
            for try await (done, value) in group { results[done] = value }
            return results.compactMap(\.self)
        }
    }
}
