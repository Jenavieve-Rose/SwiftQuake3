// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmnet.c (`BotSelectActivateWeapon`, `BotClearPath`, `AINode_Seek_ActivateEntity`)

import Quake3Assets
import Quake3BotLibrary
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The weapons a bot shoots buttons and obstacles with, in id's order of preference, each with the inventory
    /// slots of the weapon and its ammunition (`BotSelectActivateWeapon`).
    static let activateWeapons: [(weapon: Int, ammunition: Int, number: Weapon)] = [
        (BotInventory.machineGun, BotInventory.bullets, .machineGun),
        (BotInventory.shotgun, BotInventory.shells, .shotgun),
        (BotInventory.plasmaGun, BotInventory.cells, .plasmaGun),
        (BotInventory.lightningGun, BotInventory.lightningAmmunition, .lightningGun),
        (BotInventory.railgun, BotInventory.slugs, .railgun),
        (BotInventory.rocketLauncher, BotInventory.rockets, .rocketLauncher),
        (BotInventory.bfg, BotInventory.bfgAmmunition, .bfg),
    ]

    /// The weapons a bot shoots proximity mines with, in id's order of preference (`BotClearPath`).
    static let mineClearingWeapons: [(weapon: Int, ammunition: Int, number: Weapon)] = [
        (BotInventory.plasmaGun, BotInventory.cells, .plasmaGun),
        (BotInventory.rocketLauncher, BotInventory.rockets, .rocketLauncher),
        (BotInventory.bfg, BotInventory.bfgAmmunition, .bfg),
    ]

    /// Returns the first weapon of a list that an inventory holds with ammunition (`BotSelectActivateWeapon`).
    ///
    /// ```swift
    /// let weapon = NativeGame.firstLoadedWeapon(in: state.inventory, of: NativeGame.activateWeapons) ?? 0
    /// ```
    ///
    /// - Parameters:
    ///   - inventory: A bot's inventory, indexed by `INVENTORY_*`.
    ///   - weapons: The weapons, best first.
    /// - Returns: The weapon's number, or `nil` when the inventory has none of them loaded (id's -1).
    static func firstLoadedWeapon(in inventory: [Int32], of weapons: [(weapon: Int, ammunition: Int, number: Weapon)])
        -> Int32?
    {
        let loaded = weapons.first { inventory[$0.weapon] > 0 && inventory[$0.ammunition] > 0 }
        return loaded?.number.rawValue
    }

    /// Aims at and shoots a dead body wearing a kamikaze, or the nearest proximity mine on a bot's way, while the
    /// move leaves the bot's view and weapon free (`BotClearPath`).
    ///
    /// A mine counts while the bot was blocked by an avoid spot in the last five seconds and is closer than 300
    /// units. The bot fires only with the chosen weapon in hand, the target within 20 degrees of its view and
    /// nothing in the way.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - result: The frame's move result, which gets the view angles and weapon.
    /// - Throws: `EngineError` when the engine or the library fails.
    mutating func clearPath(_ client: Int, result: inout BotMoveResult) throws(EngineError) {
        let viewAndWeapon: BotMoveResultFlags = [.movementView, .movementWeapon]
        let body = bots.states[client].kamikazeBody
        if body != 0, result.flags.isDisjoint(with: viewAndWeapon) {
            let state = botVisibleEntityState(body) ?? EntityState()
            var target = state.position.base
            target.z += 8
            result.idealViewAngles = GameMath.angles(of: target - bots.states[client].eye)
            result.weapon = Self.firstLoadedWeapon(in: bots.states[client].inventory, of: Self.activateWeapons) ?? 0
            if result.weapon != 0 {
                result.flags.formUnion(viewAndWeapon)
                try shootIfAimed(client, result: &result, at: target, entity: state.number)
            }
        }
        if result.flags.contains(.blockedByAvoidSpot) {
            bots.states[client].timers.blockedByAvoidSpot = bots.floatTime + 5
        }
        guard bots.states[client].timers.blockedByAvoidSpot > bots.floatTime,
            result.flags.isDisjoint(with: viewAndWeapon)
        else { return }
        var bestDistance: Float = 300
        var bestMine: Int?
        for (index, mine) in bots.states[client].proximityMines.enumerated() {
            let state = botVisibleEntityState(mine) ?? EntityState()
            let distance = (state.position.base - bots.states[client].origin).length
            if distance < bestDistance {
                bestDistance = distance
                bestMine = index
            }
        }
        guard let bestMine else { return }
        let state = botVisibleEntityState(bots.states[client].proximityMines[bestMine]) ?? EntityState()
        var target = state.position.base
        target.z += 2
        result.idealViewAngles = GameMath.angles(of: target - bots.states[client].eye)
        result.weapon = Self.firstLoadedWeapon(in: bots.states[client].inventory, of: Self.mineClearingWeapons) ?? 0
        if result.weapon != 0 {
            result.flags.formUnion(viewAndWeapon)
            try shootIfAimed(client, result: &result, at: target, entity: state.number)
        }
    }

    /// Fires a bot's weapon when it holds the move's weapon, faces within 20 degrees of the move's view and
    /// nothing but the target stands in the way.
    ///
    /// As id's `InFieldOfVision` writes its angles back, a bot holding the weapon gets the move's pitch and yaw
    /// brought into 0 to 360 in 16-bit steps (`AngleMod`) by the test, and keeps them that way.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - result: The move result whose weapon and view the bot should have.
    ///   - target: The point to shoot at.
    ///   - entity: The target's entity number, which may block the shot.
    /// - Throws: `EngineError` when the engine fails.
    private mutating func shootIfAimed(_ client: Int, result: inout BotMoveResult, at target: Vector3, entity: Int32)
        throws(EngineError)
    {
        let state = bots.states[client]
        guard state.currentPlayerState.weapon == result.weapon else { return }
        let isAimed = try Self.isInFieldOfVision(
            viewAngles: state.viewAngles, fieldOfView: 20, angles: result.idealViewAngles)
        result.idealViewAngles.x = GameMath.normalized360(result.idealViewAngles.x)
        result.idealViewAngles.y = GameMath.normalized360(result.idealViewAngles.y)
        guard isAimed else { return }
        let trace = try botTrace(
            from: state.eye, minimums: .zero, maximums: .zero, to: target, passing: state.entity,
            mask: Int32(bitPattern: ContentFlags.shot.rawValue))
        if trace.fraction >= 1 || trace.entity == entity { try botAttack(client) }
    }

    /// Goes to press, touch or shoot the thing on top of a bot's activate stack (`AINode_Seek_ActivateEntity`).
    ///
    /// A shootable target the bot sees is shot once the bot holds the right weapon; it counts as hit when it
    /// moves. Anything else is walked to. Once activated or timed out the goal is popped: the next one gets ten
    /// seconds, and with none left the bot goes back to its nearby goal. A bot that finds an enemy fights or,
    /// wanting to retreat, takes a nearby goal, and forgets the stack.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `false` when the bot switched node; otherwise, `true`.
    /// - Throws: `EngineError` when the engine, the library or another part of the bot AI fails.
    mutating func runSeekActivateEntity(_ client: Int) throws(EngineError) -> Bool {
        if try leaveForBotCondition(
            client, observer: "active entity: observer", intermission: "activate entity: intermission",
            dead: "activate entity: bot dead", clearingActivateGoals: true)
        {
            return false
        }
        let travelFlags = try setNodeTravelFlags(client, rocketJumps: false)
        try mapScripts(client)
        bots.states[client].enemy = -1
        guard let top = bots.states[client].topActivateGoal else {
            try clearActivateGoalStack(client)
            try enter(.seekNearbyGoal, of: client, reason: "activate entity: no goal")
            return false
        }
        let goal = top.goal
        var isTargetVisible = false
        if top.shoot {
            let state = bots.states[client]
            let trace = try botTrace(
                from: state.eye, minimums: .zero, maximums: .zero, to: top.target, passing: state.entity,
                mask: Int32(bitPattern: ContentFlags.shot.rawValue))
            if trace.fraction >= 1 || trace.entity == goal.entity {
                isTargetVisible = true
                if state.currentPlayerState.weapon == top.weapon {
                    let angles = GameMath.angles(of: top.target - state.eye)
                    if try Self.isInFieldOfVision(viewAngles: state.viewAngles, fieldOfView: 20, angles: angles) {
                        try botAttack(client)
                    }
                }
            }
        }
        var result = BotMoveResult()
        if isTargetVisible {
            let information = try botEntityInformation(Int(goal.entity))
            if top.origin != information.origin { bots.states[client].topActivateGoal?.time = 0 }
            if (bots.states[client].topActivateGoal?.time ?? 0) < bots.floatTime {
                return try finishActivateGoal(client, reason: "activate entity: time out")
            }
        } else {
            if !top.shoot, try isBotTouchingGoal(bots.states[client].origin, goal) {
                bots.states[client].topActivateGoal?.time = 0
            }
            if (bots.states[client].topActivateGoal?.time ?? 0) < bots.floatTime {
                return try finishActivateGoal(client, reason: "activate entity: activated")
            }
            if try predictObstacles(client, goal: goal) { return false }
            try setUpForMovement(client)
            result = try moveBotToGoal(bots.states[client].moveState, goal, travelFlags: travelFlags)
            if result.isFailure {
                try resetBotAvoidReachabilities(bots.states[client].moveState)
                bots.states[client].topActivateGoal?.time = 0
            }
            try handleBlocking(client, result: &result, activate: true)
        }
        try clearPath(client, result: &result)
        if let current = bots.states[client].topActivateGoal, current.shoot {
            if !result.flags.contains(.movementView) {
                result.idealViewAngles = GameMath.angles(of: current.target - bots.states[client].eye)
                result.flags.insert(.movementView)
            }
            if !result.flags.contains(.movementWeapon) {
                result.flags.insert(.movementWeapon)
                let weapon = Self.firstLoadedWeapon(in: bots.states[client].inventory, of: Self.activateWeapons) ?? 0
                bots.states[client].topActivateGoal?.weapon = weapon
                result.weapon = weapon
            }
        }
        try look(client, after: result, at: goal, travelFlags: travelFlags)
        if result.flags.contains(.movementWeapon) { bots.states[client].weapon = result.weapon }
        if try findEnemy(client, current: -1) {
            if try wantsToRetreat(client) {
                try enter(.battleNearbyGoal, of: client, reason: "activate entity: found enemy")
            } else {
                try resetBotLastAvoidReachability(bots.states[client].moveState)
                try emptyBotGoalStack(bots.states[client].goalState)
                try enter(.battleFight, of: client, reason: "activate entity: found enemy")
            }
            try clearActivateGoalStack(client)
        }
        return true
    }

    /// Pops a bot's activated or timed-out activate goal; gives the next one ten seconds, or with none left
    /// returns the bot to its nearby goal.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - reason: The reason logged when the bot leaves for its nearby goal.
    /// - Returns: `false`: the frame goes on with the next goal or node.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    private mutating func finishActivateGoal(_ client: Int, reason: String) throws(EngineError) -> Bool {
        _ = try popActivateGoal(client)
        if bots.states[client].activateStack != nil {
            bots.states[client].topActivateGoal?.time = bots.floatTime + 10
            return false
        }
        try enter(.seekNearbyGoal, of: client, reason: reason)
        return false
    }

    /// Turns a moving bot's view after its move: as the move asks, around while it waits, or along its route
    /// (the view lines of `AINode_Seek_ActivateEntity` and `AINode_Seek_NBG`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - result: The frame's move result.
    ///   - goal: The goal whose route the bot looks along.
    ///   - travelFlags: The travel types (`TFL_*`) of the route.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func look(_ client: Int, after result: BotMoveResult, at goal: BotGoal, travelFlags: Int32)
        throws(EngineError)
    {
        if !result.flags.isDisjoint(with: [.movementViewSet, .movementView, .swimView]) {
            bots.states[client].idealViewAngles = result.idealViewAngles
        } else if result.flags.contains(.waiting) {
            try maybeLookAtRoamGoal(client)
        } else if !bots.states[client].flags.contains(.idealViewSet) {
            try lookAlongRoute(client, result: result, goal: goal, travelFlags: travelFlags)
            bots.states[client].idealViewAngles.z *= 0.5
        }
    }

    /// Faces a bot towards the point ``lookAheadDistance`` along its route to a goal, or along its move when
    /// there is none (`trap_BotMovementViewTarget`), without halving the roll.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - result: The frame's move result.
    ///   - goal: The goal.
    ///   - travelFlags: The travel types (`TFL_*`) of the route.
    /// - Throws: `EngineError` when the library fails.
    mutating func lookAlongRoute(_ client: Int, result: BotMoveResult, goal: BotGoal, travelFlags: Int32)
        throws(EngineError)
    {
        if let target = try botMovementViewTarget(
            bots.states[client].moveState, goal: goal, travelFlags: travelFlags, lookAhead: Self.lookAheadDistance)
        {
            lookAlong(client, target - bots.states[client].origin, halvingRoll: false)
        } else {
            lookAlong(client, result.movementDirection, halvingRoll: false)
        }
    }
}
