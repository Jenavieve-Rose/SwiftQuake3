// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_weight.c (`ReadWeightConfig`, `FreeWeightConfig`, `FuzzyWeight`,
// `FuzzyWeightUndecided`, `EvolveWeightConfig`, `InterbreedWeightConfigs`, `BotShutdownWeights`)

extension BotLibrary {
    /// Reads a weight file below `botfiles` and returns a handle on its configuration, or `nil`
    /// (`ReadWeightConfig`).
    ///
    /// While the library's `bot_reloadcharacters` variable is 0, a file read before gives the same handle without
    /// a message, and a new one takes a place in the cache; when all 128 places are taken it is an error.
    ///
    /// ```swift
    /// guard let items = library.readWeightConfiguration("bots/sarge_i.c", world: world) else { return }
    /// let wanted = library.weights[items].weight(0, inventory: inventory)
    /// ```
    ///
    /// - Parameters:
    ///   - file: The file's name below `botfiles`.
    ///   - world: Where messages are printed.
    /// - Returns: The handle, or `nil` when the cache is full, the file is missing or it has a mistake.
    public mutating func readWeightConfiguration(
        _ file: String, world: some BotLibraryImport
    ) -> WeightConfigurationHandle? {
        let isCached = variables.value(of: "bot_reloadcharacters") == 0
        var place: Int?
        if isCached {
            for index in weights.cache.indices {
                guard let position = weights.cache[index] else {
                    if place == nil { place = index }
                    continue
                }
                let handle = WeightConfigurationHandle(position: position)
                // id compares the whole name with the cached one, which it cut to 63 bytes.
                if weights[handle].file == file { return handle }
            }
            guard place != nil else {
                world.print(.error, "weightFileList was full trying to load \(file)\n")
                return nil
            }
        }
        precompiler.environment.baseFolder = "botfiles"
        guard let source = precompiler.loadSource(file) else {
            world.print(.error, "counldn't load \(file)\n")
            return nil
        }
        let (configuration, messages) = WeightConfiguration.read(file, from: source)
        for message in messages { world.print(message.kind, message.text) }
        guard let configuration else { return nil }
        world.print(.message, "loaded \(file)\n")
        let handle = weights.add(configuration)
        if let place { weights.cache[place] = handle.position }
        return handle
    }

    /// Frees a weight configuration, but only while the library's `bot_reloadcharacters` variable is set:
    /// otherwise configurations stay cached for the next bot (`FreeWeightConfig`).
    ///
    /// - Parameter handle: The configuration's handle.
    public mutating func freeWeightConfiguration(_ handle: WeightConfigurationHandle) {
        guard variables.value(of: "bot_reloadcharacters") != 0 else { return }
        weights.remove(handle)
    }

    /// Returns a weight of a configuration for an inventory, a balanced weight drawn from its range with the
    /// library's random numbers (`FuzzyWeightUndecided`).
    ///
    /// - Parameters:
    ///   - handle: The configuration.
    ///   - number: The weight's number.
    ///   - inventory: The bot's inventory.
    /// - Returns: The weight.
    public mutating func undecidedWeight(
        _ handle: WeightConfigurationHandle, _ number: Int, inventory: [Int32]
    ) -> Float {
        weights[handle].undecidedWeight(number, inventory: inventory, random: &random)
    }

    /// Moves the balanced weights of a configuration at random with the library's random numbers
    /// (`EvolveWeightConfig`).
    ///
    /// - Parameter handle: The configuration, which every holder of the handle sees evolved.
    public mutating func evolveWeightConfiguration(_ handle: WeightConfigurationHandle) {
        weights[handle].evolve(random: &random)
    }

    /// Sets the balanced weights of one configuration to the means of two others' (`InterbreedWeightConfigs`).
    ///
    /// Any of the three may be the same configuration, as when bots share a cached file.
    ///
    /// - Parameters:
    ///   - first: One parent.
    ///   - second: The other parent.
    ///   - child: The configuration that changes.
    ///   - world: Where errors are printed.
    public mutating func interbreedWeightConfigurations(
        _ first: WeightConfigurationHandle, _ second: WeightConfigurationHandle, into child: WeightConfigurationHandle,
        world: some BotLibraryImport
    ) {
        let (one, two) = (weights[first], weights[second])
        weights[child].interbreed(one, two) { world.print(.error, $0) }
    }

    /// Frees every weight configuration and empties the cache (`BotShutdownWeights`).
    ///
    /// id frees only the cached ones here; the others belong to the goal and weapon states, which the library
    /// shuts down first, so nothing is left either way.
    public mutating func shutDownWeights() { weights = WeightConfigurations() }
}
