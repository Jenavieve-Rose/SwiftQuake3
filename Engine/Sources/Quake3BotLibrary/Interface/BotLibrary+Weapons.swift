// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_weap.c (`BotSetupWeaponAI`, `BotShutdownWeaponAI`, `BotAllocWeaponState`,
// `BotFreeWeaponState`, `BotResetWeaponState`, `BotLoadWeaponWeights`, `BotFreeWeaponWeights`,
// `BotGetWeaponInfo`, `BotChooseBestFightWeapon`, `BotValidWeaponNumber`, `WeaponWeightIndex`)

import Quake3Foundation

extension BotLibrary {
    /// Reads the weapon configuration the `weaponconfig` variable names (`BotSetupWeaponAI`).
    ///
    /// - Parameter world: The world, for messages.
    /// - Returns: ``BotLibraryStatus/noError``, or ``BotLibraryStatus/cannotLoadWeaponConfiguration``.
    mutating func setUpWeapons(world: some BotLibraryImport) -> BotLibraryStatus {
        let file = variables.variable("weaponconfig", default: "weapons.c").text
        var weaponCount = AASWorld.truncatedInt32(variables.value("max_weaponinfo", default: "32"))
        if weaponCount < 0 {
            world.print(.error, "max_weaponinfo = \(weaponCount)\n")
            weaponCount = 32
            variables.set("max_weaponinfo", to: "32")
        }
        var projectileCount = AASWorld.truncatedInt32(variables.value("max_projectileinfo", default: "32"))
        if projectileCount < 0 {
            world.print(.error, "max_projectileinfo = \(projectileCount)\n")
            projectileCount = 32
            variables.set("max_projectileinfo", to: "32")
        }
        weapons.configuration = WeaponConfiguration.load(
            String(gameBytes: file.gameBytes.prefix(143)), weaponCount: Int(weaponCount),
            projectileCount: Int(projectileCount), precompiler: &precompiler, print: world.print)
        guard weapons.configuration != nil else {
            world.print(.fatal, "couldn't load the weapon config\n")
            return .cannotLoadWeaponConfiguration
        }
        return .noError
    }

    /// Frees the weapon configuration and every weapon state (`BotShutdownWeaponAI`).
    ///
    /// - Parameter world: The world, for messages.
    mutating func shutDownWeapons(world: some BotLibraryImport) {
        weapons.configuration = nil
        for handle in 1...BotWeaponSystem.maximumStates where weapons.states[handle] != nil {
            freeWeaponState(Int32(handle), world: world)
        }
    }

    /// Allocates a weapon state for a bot (`BotAllocWeaponState`).
    ///
    /// - Returns: The state's handle, 1 to 64, or 0 when every state is in use.
    public mutating func allocateWeaponState() -> Int32 {
        for handle in 1...BotWeaponSystem.maximumStates where weapons.states[handle] == nil {
            weapons.states[handle] = BotWeaponState()
            return Int32(handle)
        }
        return 0
    }

    /// Frees a weapon state and its weights (`BotFreeWeaponState`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public mutating func freeWeaponState(_ handle: Int32, world: some BotLibraryImport) {
        guard handle > 0 && handle <= Int32(BotWeaponSystem.maximumStates) else {
            world.print(.fatal, "move state handle \(handle) out of range\n")
            return
        }
        guard weapons.states[Int(handle)] != nil else {
            world.print(.fatal, "invalid move state \(handle)\n")
            return
        }
        freeWeaponWeights(handle, world: world)
        weapons.states[Int(handle)] = nil
    }

    /// Resets a weapon state, which keeps its weights (`BotResetWeaponState`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public mutating func resetWeaponState(_ handle: Int32, world: some BotLibraryImport) {
        _ = weapons.state(handle, print: world.print)
    }

    /// Loads a bot's weapon weights into its weapon state (`BotLoadWeaponWeights`).
    ///
    /// ```swift
    /// let status = library.loadWeaponWeights(state, file: "bots/sarge_w.c", world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - file: The weight file's path below `botfiles`.
    ///   - world: The world, for messages.
    /// - Returns: ``BotLibraryStatus/noError``, ``BotLibraryStatus/cannotLoadWeaponWeights`` for a bad handle or
    ///   file, or ``BotLibraryStatus/cannotLoadWeaponConfiguration`` without a weapon configuration.
    public mutating func loadWeaponWeights(_ handle: Int32, file: String, world: some BotLibraryImport)
        -> BotLibraryStatus
    {
        guard weapons.state(handle, print: world.print) != nil else { return .cannotLoadWeaponWeights }
        freeWeaponWeights(handle, world: world)
        let configuration = readWeightConfiguration(file, world: world)
        weapons.states[Int(handle)]?.weights = configuration
        guard let configuration else {
            world.print(.fatal, "couldn't load weapon config \(file)\n")
            return .cannotLoadWeaponWeights
        }
        guard let weaponConfiguration = weapons.configuration else { return .cannotLoadWeaponConfiguration }
        weapons.states[Int(handle)]?.weightIndex = weaponConfiguration.weapons.map {
            weights[configuration].number(ofWeightNamed: $0.name)
        }
        return .noError
    }

    /// Frees the weights of a weapon state (`BotFreeWeaponWeights`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    mutating func freeWeaponWeights(_ handle: Int32, world: some BotLibraryImport) {
        guard let state = weapons.state(handle, print: world.print) else { return }
        if let configuration = state.weights { freeWeightConfiguration(configuration) }
        weapons.states[Int(handle)]?.weights = nil
        weapons.states[Int(handle)]?.weightIndex = []
    }

    /// Returns a weapon's description (`BotGetWeaponInfo`).
    ///
    /// id checked the number against the count of weapon numbers with `>`, so it read one past the end for the
    /// last; that number answers `nil` here.
    ///
    /// - Parameters:
    ///   - handle: The asking bot's weapon state.
    ///   - weapon: The weapon's number, from 1.
    ///   - world: The world, for messages.
    /// - Returns: The description, or `nil` (leaving the game's copy as it was) for a bad number or state.
    public func weaponInformation(_ handle: Int32, weapon: Int32, world: some BotLibraryImport)
        -> WeaponInformation?
    {
        let count = weapons.configuration?.weapons.count ?? 0
        guard weapon > 0 && Int(weapon) <= count else {
            world.print(.error, "weapon number out of range\n")
            return nil
        }
        guard weapons.state(handle, print: world.print) != nil, let configuration = weapons.configuration,
            Int(weapon) < configuration.weapons.count
        else { return nil }
        return configuration.weapons[Int(weapon)]
    }

    /// Returns the weapon whose weight is greatest for an inventory (`BotChooseBestFightWeapon`).
    ///
    /// ```swift
    /// let weapon = library.chooseBestFightWeapon(state, inventory: inventory, world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - handle: The bot's weapon state.
    ///   - inventory: The bot's inventory, indexed as the weight files' `INVENTORY_*` numbers.
    ///   - world: The world, for messages.
    /// - Returns: The weapon's number, or 0 when no weapon weighs more than 0 or the state has no weights.
    public func chooseBestFightWeapon(_ handle: Int32, inventory: [Int32], world: some BotLibraryImport) -> Int32 {
        guard let state = weapons.state(handle, print: world.print), let configuration = weapons.configuration,
            let weightHandle = state.weights
        else { return 0 }
        let weightConfiguration = weights[weightHandle]
        var best: (weight: Float, weapon: Int32) = (0, 0)
        for (number, weapon) in configuration.weapons.enumerated() where weapon.isValid {
            let index = number < state.weightIndex.count ? state.weightIndex[number] : -1
            guard index >= 0 else { continue }
            let weight = weightConfiguration.weight(Int(index), inventory: inventory)
            if weight > best.weight { best = (weight, Int32(number)) }
        }
        return best.weapon
    }
}
