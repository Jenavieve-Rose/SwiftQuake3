// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_goal.c (`BotSetupGoalAI`, `BotShutdownGoalAI`, `BotAllocGoalState`,
// `BotFreeGoalState`, `BotResetGoalState`, `BotLoadItemWeights`, `BotFreeItemWeights`, `ItemWeightIndex`,
// `BotMutateGoalFuzzyLogic`,
// `BotInterbreedGoalFuzzyLogic`)

import Quake3Foundation

extension BotLibrary {
    /// Reads the item configuration the `itemconfig` variable names and the game type (`BotSetupGoalAI`).
    ///
    /// - Parameter world: The world, for messages.
    /// - Returns: ``BotLibraryStatus/noError``, or ``BotLibraryStatus/cannotLoadItemConfiguration``.
    mutating func setUpGoals(world: some BotLibraryImport) -> BotLibraryStatus {
        goals.gameType = AASWorld.truncatedInt32(variables.value("g_gametype", default: "0"))
        let file = variables.variable("itemconfig", default: "items.c").text
        var capacity = AASWorld.truncatedInt32(variables.value("max_iteminfo", default: "256"))
        if capacity < 0 {
            world.print(.error, "max_iteminfo = \(capacity)\n")
            capacity = 256
            variables.set("max_iteminfo", to: "256")
        }
        goals.items = ItemConfiguration.load(
            String(gameBytes: file.gameBytes.prefix(143)), capacity: Int(capacity), precompiler: &precompiler,
            print: world.print)
        guard goals.items != nil else {
            world.print(.fatal, "couldn't load item config\n")
            return .cannotLoadItemConfiguration
        }
        _ = variables.variable("droppedweight", default: "1000")
        return .noError
    }

    /// Frees the item configuration, the level's items, locations and camp spots, and every goal state
    /// (`BotShutdownGoalAI`).
    ///
    /// - Parameter world: The world, for messages.
    mutating func shutDownGoals(world: some BotLibraryImport) {
        goals.items = nil
        goals.levelItems = []
        goals.levelItemCapacity = 0
        goals.mapItemCount = 0
        goals.locations = []
        goals.campSpots = []
        for handle in 1...BotGoalSystem.maximumStates where goals.states[handle] != nil {
            freeGoalState(Int32(handle), world: world)
        }
    }

    /// Allocates a goal state for a client (`BotAllocGoalState`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The state's handle, 1 to 64, or 0 when every state is in use.
    public mutating func allocateGoalState(client: Int32) -> Int32 {
        for handle in 1...BotGoalSystem.maximumStates where goals.states[handle] == nil {
            goals.states[handle] = BotGoalState(client: client)
            return Int32(handle)
        }
        return 0
    }

    /// Frees a goal state and its item weights (`BotFreeGoalState`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public mutating func freeGoalState(_ handle: Int32, world: some BotLibraryImport) {
        guard handle > 0 && handle <= Int32(BotGoalSystem.maximumStates) else {
            world.print(.fatal, "goal state handle \(handle) out of range\n")
            return
        }
        guard goals.states[Int(handle)] != nil else {
            world.print(.fatal, "invalid goal state handle \(handle)\n")
            return
        }
        freeItemWeights(handle, world: world)
        goals.states[Int(handle)] = nil
    }

    /// Empties a goal state's stack and avoided goals (`BotResetGoalState`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public mutating func resetGoalState(_ handle: Int32, world: some BotLibraryImport) {
        guard goals.state(handle, print: world.print) != nil else { return }
        goals.states[Int(handle)]?.stack = Array(repeating: BotGoal(), count: BotGoalSystem.maximumGoalStack)
        goals.states[Int(handle)]?.top = 0
        resetAvoidGoals(handle, world: world)
    }

    /// Loads a bot's item weights into its goal state (`BotLoadItemWeights`).
    ///
    /// ```swift
    /// let status = library.loadItemWeights(state, file: "bots/sarge_i.c", world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - file: The weight file's path below `botfiles`.
    ///   - world: The world, for messages.
    /// - Returns: ``BotLibraryStatus/noError``, or ``BotLibraryStatus/cannotLoadItemWeights``.
    public mutating func loadItemWeights(_ handle: Int32, file: String, world: some BotLibraryImport)
        -> BotLibraryStatus
    {
        guard goals.state(handle, print: world.print) != nil else { return .cannotLoadItemWeights }
        let configuration = readWeightConfiguration(file, world: world)
        goals.states[Int(handle)]?.weights = configuration
        guard let configuration else {
            world.print(.fatal, "couldn't load weights\n")
            return .cannotLoadItemWeights
        }
        guard let items = goals.items else { return .cannotLoadItemWeights }
        goals.states[Int(handle)]?.weightIndex = items.items.map {
            weights[configuration].number(ofWeightNamed: $0.className)
        }
        return .noError
    }

    /// Frees the item weights of a goal state (`BotFreeItemWeights`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public mutating func freeItemWeights(_ handle: Int32, world: some BotLibraryImport) {
        guard let state = goals.state(handle, print: world.print) else { return }
        if let configuration = state.weights { freeWeightConfiguration(configuration) }
    }

    /// Mutates a goal state's item weights (`BotMutateGoalFuzzyLogic`); id ignores the range.
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public mutating func mutateGoalFuzzyLogic(_ handle: Int32, world: some BotLibraryImport) {
        guard let configuration = goals.state(handle, print: world.print)?.weights else { return }
        evolveWeightConfiguration(configuration)
    }

    /// Breeds a child goal state's item weights from two parents' (`BotInterbreedGoalFuzzyLogic`).
    ///
    /// - Parameters:
    ///   - first: The first parent's handle.
    ///   - second: The second parent's handle.
    ///   - child: The child's handle.
    ///   - world: The world, for messages.
    public mutating func interbreedGoalFuzzyLogic(
        _ first: Int32, _ second: Int32, child: Int32, world: some BotLibraryImport
    ) {
        let parents = (
            goals.state(first, print: world.print)?.weights, goals.state(second, print: world.print)?.weights
        )
        guard let one = parents.0, let two = parents.1,
            let offspring = goals.state(child, print: world.print)?.weights
        else { return }
        interbreedWeightConfigurations(one, two, into: offspring, world: world)
    }
}
