// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_weight.c (`weightFileList`, `MAX_WEIGHT_FILES`)

/// A handle on a weight configuration the library holds.
///
/// id handed out pointers to its configurations, and several goal states could share the one a file's cache
/// held, so that evolving it changed it for all of them. The port gives out handles into
/// ``WeightConfigurations`` instead, which share the same way.
///
/// ```swift
/// if let items = library.readWeightConfiguration("bots/sarge_i.c", world: world) {
///     let wanted = library.weights[items].weight(0, inventory: inventory)
/// }
/// ```
public struct WeightConfigurationHandle: Hashable, Sendable {
    /// The configuration's position in the library's store.
    public let position: Int
}

/// The weight configurations the library holds, and its cache of them by file (`weightFileList`,
/// `be_ai_weight.c`).
///
/// Reading a weight file (``BotLibrary/readWeightConfiguration(_:world:)``) adds its configuration here and gives
/// a handle on it. While the library's `bot_reloadcharacters` variable is 0, the configuration is also cached by
/// file name in one of 128 places, and reading the same file again gives the same handle. The library frees
/// everything when it shuts down.
public struct WeightConfigurations: Sendable, Equatable {
    /// The number of files the cache holds (`MAX_WEIGHT_FILES`).
    public static let cacheCount = 128

    /// Every configuration, `nil` where one was freed; a handle's position is its index.
    var store: [WeightConfiguration?] = []

    /// The cache: for each of its places, the position in ``store`` of a configuration, or `nil` where the place
    /// is free.
    var cache = [Int?](repeating: nil, count: cacheCount)

    /// Creates a store with no configurations.
    public init() {}

    /// Accesses the configuration a handle names.
    ///
    /// - Parameter handle: The handle, which must name a configuration that isn't freed.
    /// - Returns: The configuration.
    public subscript(handle: WeightConfigurationHandle) -> WeightConfiguration {
        get {
            guard let configuration = store[handle.position] else {
                preconditionFailure("A freed weight configuration was used")
            }
            return configuration
        }
        set { store[handle.position] = newValue }
    }

    /// Returns `true` if a handle names a configuration that isn't freed; otherwise, `false`.
    ///
    /// - Parameter handle: The handle.
    /// - Returns: Whether the handle can be used.
    public func contains(_ handle: WeightConfigurationHandle) -> Bool {
        store.indices.contains(handle.position) && store[handle.position] != nil
    }

    /// Adds a configuration in the first free position and returns its handle.
    ///
    /// - Parameter configuration: The configuration.
    /// - Returns: Its handle.
    mutating func add(_ configuration: WeightConfiguration) -> WeightConfigurationHandle {
        if let position = store.firstIndex(where: { $0 == nil }) {
            store[position] = configuration
            return WeightConfigurationHandle(position: position)
        }
        store.append(configuration)
        return WeightConfigurationHandle(position: store.count - 1)
    }

    /// Frees a configuration, and its place in the cache if it has one.
    ///
    /// - Parameter handle: The configuration's handle.
    mutating func remove(_ handle: WeightConfigurationHandle) {
        guard contains(handle) else { return }
        store[handle.position] = nil
        for place in cache.indices where cache[place] == handle.position { cache[place] = nil }
    }
}
