// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_syscalls.c (the movement AI's and weapon AI's `trap_Bot*` calls)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Gives a bot a state in the movement AI (`trap_BotAllocMoveState`).
    ///
    /// - Returns: The move state, or `nil` when the library has none free.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func allocateBotMoveState() throws(EngineError) -> BotMoveStateHandle? {
        let handle = try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.allocateMoveState()
        }
        return BotMoveStateHandle(rawValue: handle)
    }

    /// Frees a move state (`trap_BotFreeMoveState`).
    ///
    /// - Parameter moveState: The move state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func freeBotMoveState(_ moveState: BotMoveStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.freeMoveState(moveState?.rawValue ?? 0, world: world)
        }
    }

    /// Gives a move state the bot's position for this frame (`trap_BotInitMoveState`).
    ///
    /// - Parameters:
    ///   - moveState: The move state.
    ///   - move: The bot's position.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func initialiseBotMoveState(_ moveState: BotMoveStateHandle?, _ move: BotInitialMove) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.initializeMoveState(moveState?.rawValue ?? 0, move, world: world)
        }
    }

    /// Clears a move state (`trap_BotResetMoveState`).
    ///
    /// - Parameter moveState: The move state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func resetBotMoveState(_ moveState: BotMoveStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.resetMoveState(moveState?.rawValue ?? 0, world: world)
        }
    }

    /// Moves a bot along the route to a goal for this frame (`trap_BotMoveToGoal`).
    ///
    /// - Parameters:
    ///   - moveState: The bot's move state.
    ///   - goal: The goal.
    ///   - travelFlags: The ways of travel allowed, `TFL_*` bits.
    /// - Returns: What the movement did.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func moveBotToGoal(_ moveState: BotMoveStateHandle?, _ goal: BotGoal, travelFlags: Int32)
        throws(EngineError) -> BotMoveResult
    {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.moveToGoal(
                moveState?.rawValue ?? 0, goal: goal, travelFlags: AASRouteFlags(rawValue: travelFlags), world: world)
        }
    }

    /// Moves a bot in a direction for this frame, and returns whether it could (`trap_BotMoveInDirection`).
    ///
    /// - Parameters:
    ///   - moveState: The bot's move state.
    ///   - direction: The direction.
    ///   - speed: The speed, up to 400.
    ///   - type: How to move.
    /// - Returns: `true` if the bot moved; otherwise, `false`.
    /// - Throws: `EngineError` when the library is already in use.
    @discardableResult
    mutating func moveBot(_ moveState: BotMoveStateHandle?, direction: Vector3, speed: Float, type: BotMovementType)
        throws(EngineError) -> Bool
    {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.moveInDirection(
                moveState?.rawValue ?? 0, direction: direction, speed: speed, type: type, world: world)
        }
    }

    /// Clears the reachabilities a move state avoids (`trap_BotResetAvoidReach`).
    ///
    /// - Parameter moveState: The move state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func resetBotAvoidReachabilities(_ moveState: BotMoveStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.resetAvoidReachabilities(moveState?.rawValue ?? 0, world: world)
        }
    }

    /// Stops a move state avoiding its last avoided reachability (`trap_BotResetLastAvoidReach`).
    ///
    /// - Parameter moveState: The move state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func resetBotLastAvoidReachability(_ moveState: BotMoveStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.resetLastAvoidReachability(moveState?.rawValue ?? 0, world: world)
        }
    }

    /// Adds a spot a move state avoids, or clears them (`trap_BotAddAvoidSpot`).
    ///
    /// - Parameters:
    ///   - moveState: The move state.
    ///   - origin: The spot.
    ///   - radius: How far around it to avoid.
    ///   - kind: How to avoid it.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func addBotAvoidSpot(
        _ moveState: BotMoveStateHandle?, origin: Vector3, radius: Float, kind: BotAvoidSpotKind
    ) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.addAvoidSpot(
                moveState?.rawValue ?? 0, origin: origin, radius: radius, kind: kind.rawValue, world: world)
        }
    }

    /// Returns the reachability area of a point, from the ground under it (`trap_BotReachabilityArea`).
    ///
    /// - Parameters:
    ///   - origin: The point.
    ///   - client: The client the area's ground trace passes through (id's game names it `testground` and never
    ///     calls it).
    /// - Returns: The area, 0 for none.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botReachabilityArea(_ origin: Vector3, client: Int) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.reachabilityArea(at: origin, client: Int32(client), world: world)
        }
    }

    /// Returns a point along the route to a goal for a bot to look at (`trap_BotMovementViewTarget`).
    ///
    /// - Parameters:
    ///   - moveState: The bot's move state.
    ///   - goal: The goal.
    ///   - travelFlags: The ways of travel allowed, `TFL_*` bits.
    ///   - lookAhead: How far along the route to look.
    /// - Returns: The point, or `nil` when there is none.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botMovementViewTarget(
        _ moveState: BotMoveStateHandle?, goal: BotGoal, travelFlags: Int32, lookAhead: Float
    ) throws(EngineError) -> Vector3? {
        var target = Vector3.zero
        let found = try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.movementViewTarget(
                moveState?.rawValue ?? 0, goal: goal, travelFlags: AASRouteFlags(rawValue: travelFlags),
                lookAhead: lookAhead,
                target: &target, world: world)
        }
        return found ? target : nil
    }

    /// Returns where a goal becomes visible along the route to it (`trap_BotPredictVisiblePosition`).
    ///
    /// - Parameters:
    ///   - origin: The start point.
    ///   - area: The start area.
    ///   - goal: The goal.
    ///   - travelFlags: The ways of travel allowed, `TFL_*` bits.
    /// - Returns: The point, or `nil` when there is none.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func predictBotVisiblePosition(origin: Vector3, area: Int32, goal: BotGoal, travelFlags: Int32)
        throws(EngineError) -> Vector3?
    {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.predictVisiblePosition(
                origin: origin, area: area, goal: goal, travelFlags: AASRouteFlags(rawValue: travelFlags), world: world)
        }
    }

    /// Gives a bot a state in the weapon AI (`trap_BotAllocWeaponState`).
    ///
    /// - Returns: The weapon state, or `nil` when the library has none free.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func allocateBotWeaponState() throws(EngineError) -> BotWeaponStateHandle? {
        let handle = try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in
            library.allocateWeaponState()
        }
        return BotWeaponStateHandle(rawValue: handle)
    }

    /// Frees a weapon state (`trap_BotFreeWeaponState`).
    ///
    /// - Parameter weaponState: The weapon state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func freeBotWeaponState(_ weaponState: BotWeaponStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.freeWeaponState(weaponState?.rawValue ?? 0, world: world)
        }
    }

    /// Clears a weapon state, keeping its weights (`trap_BotResetWeaponState`).
    ///
    /// - Parameter weaponState: The weapon state.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func resetBotWeaponState(_ weaponState: BotWeaponStateHandle?) throws(EngineError) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.resetWeaponState(weaponState?.rawValue ?? 0, world: world)
        }
    }

    /// Loads a weapon state's weights, and returns the library's status (`trap_BotLoadWeaponWeights`).
    ///
    /// - Parameters:
    ///   - weaponState: The weapon state.
    ///   - file: The weapon weight file.
    /// - Returns: The library's `BLERR_*` status.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func loadBotWeaponWeights(_ weaponState: BotWeaponStateHandle?, file: String) throws(EngineError)
        -> Int32
    {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.loadWeaponWeights(weaponState?.rawValue ?? 0, file: file, world: world).rawValue
        }
    }

    /// Returns the best weapon to fight with from an inventory (`trap_BotChooseBestFightWeapon`).
    ///
    /// - Parameters:
    ///   - weaponState: The bot's weapon state.
    ///   - inventory: The bot's inventory.
    /// - Returns: The weapon's number.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func chooseBestBotFightWeapon(_ weaponState: BotWeaponStateHandle?, inventory: [Int32])
        throws(EngineError) -> Int32
    {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.chooseBestFightWeapon(weaponState?.rawValue ?? 0, inventory: inventory, world: world)
        }
    }

    /// Returns what the weapon AI knows of a weapon (`trap_BotGetWeaponInfo`).
    ///
    /// - Parameters:
    ///   - weaponState: The bot's weapon state.
    ///   - weapon: The weapon's number.
    /// - Returns: The weapon's information, empty for a weapon number the configuration doesn't have (id leaves the
    ///   caller's structure as it was).
    /// - Throws: `EngineError` when the library is already in use.
    mutating func botWeaponInformation(_ weaponState: BotWeaponStateHandle?, weapon: Int32) throws(EngineError)
        -> Quake3BotLibrary.WeaponInformation
    {
        let information = try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.weaponInformation(weaponState?.rawValue ?? 0, weapon: weapon, world: world)
        }
        return information ?? Quake3BotLibrary.WeaponInformation()
    }
}
