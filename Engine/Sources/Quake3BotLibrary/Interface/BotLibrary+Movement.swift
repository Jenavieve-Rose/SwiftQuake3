// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_move.c (`BotSetupMoveAI`, `BotShutdownMoveAI`, `BotSetBrushModelTypes`,
// `BotAllocMoveState`, `BotFreeMoveState`, `BotInitMoveState`, `BotResetMoveState`, `BotResetAvoidReach`,
// `BotResetLastAvoidReach`, `BotAddToAvoidReach`, `BotAddAvoidSpot`, `BotMoveInDirection`,
// `BotSwimInDirection`)

public import Quake3Foundation

extension BotLibrary {
    /// Makes the movement AI's variables and finds the brush models' kinds (`BotSetupMoveAI`).
    ///
    /// - Parameter world: The world, for messages.
    /// - Returns: ``BotLibraryStatus/noError``.
    mutating func setUpMovement(world: some BotLibraryImport) -> BotLibraryStatus {
        setBrushModelTypes(world: world)
        let defaults = [
            ("sv_step", "18"), ("sv_maxbarrier", "32"), ("sv_gravity", "800"), ("weapindex_rocketlauncher", "5"),
            ("weapindex_bfg10k", "9"), ("weapindex_grapple", "10"), ("entitytypemissile", "3"),
            ("offhandgrapple", "0"), ("cmd_grappleon", "grappleon"), ("cmd_grappleoff", "grappleoff"),
        ]
        for (name, text) in defaults { _ = variables.variable(name, default: text) }
        return .noError
    }

    /// Frees every move state (`BotShutdownMoveAI`).
    mutating func shutDownMovement() {
        movement.states = Array(repeating: nil, count: BotMovementSystem.maximumStates + 1)
    }

    /// Finds the kind of each brush model from the map's `func_bobbing`, `func_plat`, `func_door` and
    /// `func_static` entities (`BotSetBrushModelTypes`).
    ///
    /// - Parameter world: The world, for messages.
    mutating func setBrushModelTypes(world: some BotLibraryImport) {
        movement.modelKinds = Array(repeating: .other, count: BotMovementSystem.modelCount + 1)
        let entities = navigation.bspEntities
        var entity = entities.next(after: 0)
        while entity != 0 {
            defer { entity = entities.next(after: entity) }
            guard let className = entities.value(forKey: "classname", in: entity, capacity: 128, engine: world),
                let model = entities.value(forKey: "model", in: entity, capacity: 128, engine: world)
            else { continue }
            let number = model.isEmpty ? 0 : String(gameBytes: Array(model.gameBytes.dropFirst())).integerPrefix
            guard number >= 0 && number <= Int32(BotMovementSystem.modelCount) else {
                world.print(.message, "entity \(className) model number out of range\n")
                continue
            }
            let kinds: [(String, BotModelKind)] = [
                ("func_bobbing", .bobbing), ("func_plat", .plat), ("func_door", .door), ("func_static", .staticModel),
            ]
            let name = className.gameBytes.map(Self.lowercased)
            if let kind = kinds.first(where: { $0.0.gameBytes == name })?.1 { movement.modelKinds[Int(number)] = kind }
        }
    }

    /// Allocates a move state (`BotAllocMoveState`).
    ///
    /// - Returns: The state's handle, 1 to 64, or 0 when every state is in use.
    public mutating func allocateMoveState() -> Int32 {
        for handle in 1...BotMovementSystem.maximumStates where movement.states[handle] == nil {
            movement.states[handle] = BotMoveState()
            return Int32(handle)
        }
        return 0
    }

    /// Frees a move state (`BotFreeMoveState`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public mutating func freeMoveState(_ handle: Int32, world: some BotLibraryImport) {
        guard movement.state(handle, print: world.print) != nil else { return }
        movement.states[Int(handle)] = nil
    }

    /// Gives a move state the bot's origin, velocity, view and flags for this frame (`BotInitMoveState`).
    ///
    /// The flags on ground, teleported, water jump, walk and grapple pull are replaced by the given ones; the
    /// others are kept.
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - initial: The bot's values.
    ///   - world: The world, for messages.
    public mutating func initializeMoveState(_ handle: Int32, _ initial: BotInitialMove, world: some BotLibraryImport) {
        guard var state = movement.state(handle, print: world.print) else { return }
        state.origin = initial.origin
        state.velocity = initial.velocity
        state.viewOffset = initial.viewOffset
        state.entity = initial.entity
        state.client = initial.client
        state.thinkTime = initial.thinkTime
        state.presence = initial.presence
        state.viewAngles = initial.viewAngles
        let replaced: BotMovementFlags = [.onGround, .teleported, .waterJump, .walk, .grapplePull]
        state.flags.subtract(replaced)
        state.flags.formUnion(initial.addedFlags.intersection(replaced))
        movement.states[Int(handle)] = state
    }

    /// Clears a move state (`BotResetMoveState`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public mutating func resetMoveState(_ handle: Int32, world: some BotLibraryImport) {
        guard movement.state(handle, print: world.print) != nil else { return }
        movement.states[Int(handle)] = BotMoveState()
    }

    /// Forgets the reachabilities a state avoids (`BotResetAvoidReach`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public mutating func resetAvoidReachabilities(_ handle: Int32, world: some BotLibraryImport) {
        guard var state = movement.state(handle, print: world.print) else { return }
        let count = BotMoveState.maximumAvoidReachabilities
        state.avoidReachabilities = Array(repeating: 0, count: count)
        state.avoidReachabilityTimes = Array(repeating: 0, count: count)
        state.avoidReachabilityTries = Array(repeating: 0, count: count)
        movement.states[Int(handle)] = state
    }

    /// Stops avoiding the reachability avoided last (`BotResetLastAvoidReach`).
    ///
    /// id tested the tries one past the array (`avoidreachtries[i]` after its loop), which is the first float of
    /// the first avoid spot's origin read as an integer; that is repeated.
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - world: The world, for messages.
    public mutating func resetLastAvoidReachability(_ handle: Int32, world: some BotLibraryImport) {
        guard var state = movement.state(handle, print: world.print) else { return }
        var latest: (time: Float, index: Int) = (0, 0)
        for index in state.avoidReachabilityTimes.indices where state.avoidReachabilityTimes[index] > latest.time {
            latest = (state.avoidReachabilityTimes[index], index)
        }
        guard latest.time != 0 else { return }
        state.avoidReachabilityTimes[latest.index] = 0
        if Int32(bitPattern: state.avoidSpots[0].origin.x.bitPattern) > 0 {
            state.avoidReachabilityTries[latest.index] -= 1
        }
        movement.states[Int(handle)] = state
    }

    /// Avoids a reachability for a while, counting the tries (`BotAddToAvoidReach`).
    ///
    /// - Parameters:
    ///   - state: The bot's move state.
    ///   - number: The reachability.
    ///   - time: The seconds to avoid it.
    func addToAvoidReachabilities(_ state: inout BotMoveState, number: Int32, time: Float) {
        let now = navigation.time
        if let slot = state.avoidReachabilities.firstIndex(of: number) {
            state.avoidReachabilityTries[slot] =
                state.avoidReachabilityTimes[slot] > now
                ? state.avoidReachabilityTries[slot] + 1 : 1
            state.avoidReachabilityTimes[slot] = now + time
        } else if let slot = state.avoidReachabilityTimes.firstIndex(where: { $0 < now }) {
            state.avoidReachabilities[slot] = number
            state.avoidReachabilityTimes[slot] = now + time
            state.avoidReachabilityTries[slot] = 1
        }
    }

    /// Adds a spot the bot keeps away from, or clears them all for ``BotAvoidSpotKind/clear``
    /// (`BotAddAvoidSpot`).
    ///
    /// - Parameters:
    ///   - handle: The state's handle.
    ///   - origin: The spot.
    ///   - radius: How far to keep away.
    ///   - kind: How hard to avoid it, as the game passes it (0 clears).
    ///   - world: The world, for messages.
    public mutating func addAvoidSpot(
        _ handle: Int32, origin: Vector3, radius: Float, kind: Int32, world: some BotLibraryImport
    ) {
        guard var state = movement.state(handle, print: world.print) else { return }
        if kind == 0 {
            state.avoidSpotCount = 0
        } else if state.avoidSpotCount < BotMoveState.maximumAvoidSpots {
            state.avoidSpots[state.avoidSpotCount] = BotAvoidSpot(origin: origin, radius: radius, kind: kind)
            state.avoidSpotCount += 1
        }
        movement.states[Int(handle)] = state
    }

    /// Moves a bot in a direction, swimming or walking (`BotMoveInDirection`).
    ///
    /// ```swift
    /// let moved = library.moveInDirection(state, direction: forward, speed: 400, type: [.walk], world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - handle: The bot's move state.
    ///   - direction: The direction.
    ///   - speed: The speed, up to 400.
    ///   - type: How to move: walk, crouch or jump.
    ///   - world: The world, for traces.
    /// - Returns: `true` if the bot moves; `false` when the move would end badly or the state is wrong.
    public mutating func moveInDirection(
        _ handle: Int32, direction: Vector3, speed: Float, type: BotMovementType, world: some BotLibraryImport
    ) -> Bool {
        guard var state = movement.state(handle, print: world.print) else { return false }
        defer { movement.states[Int(handle)] = state }
        guard !navigation.isSwimming(state.origin, engine: world) else {
            var normal = direction
            _ = normal.normalize()
            actions.move(client: state.client, direction: normal, speed: speed)
            return true
        }
        return walkInDirection(&state, direction: direction, speed: speed, type: type, world: world)
    }
}
