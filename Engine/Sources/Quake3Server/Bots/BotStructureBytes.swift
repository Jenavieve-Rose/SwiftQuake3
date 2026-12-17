// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/be_ai_goal.h (`bot_goal_t`), game/be_ai_move.h (`bot_initmove_t`, `bot_moveresult_t`),
// game/be_ai_weap.h (`weaponinfo_t`, `projectileinfo_t`), game/botlib.h (`bot_entitystate_t`)

import Quake3BotLibrary
import Quake3Foundation
import Quake3VM

/// The bytes of one of the bot library's structures in a game module's memory, read or written field by field.
///
/// The bot library's calls pass structures by address; the bridge copies a structure out whole, reads its fields
/// at the offsets ``BotMemoryLayout`` gives, and for a result fills the bytes and copies them back whole, as id's
/// library writes through the pointer. Values are little-endian, as in the module's memory.
///
/// ```swift
/// var bytes = BotStructureBytes(count: BotMemoryLayout.Goal.size)
/// bytes.store(goal)
/// try memory.writeBytes(bytes.bytes, at: address)
/// ```
struct BotStructureBytes {
    /// The structure's bytes.
    var bytes: [UInt8]

    /// Creates zeroed bytes for a structure of `count` bytes.
    ///
    /// - Parameter count: The structure's size.
    init(count: Int) { bytes = Array(repeating: 0, count: count) }

    /// Copies a structure out of a module's memory.
    ///
    /// - Parameters:
    ///   - address: Where it starts.
    ///   - count: Its size.
    ///   - memory: The module's memory.
    /// - Throws: `VMError.Reason.invalidAddress` when it isn't all in the memory.
    init(at address: VMAddress, count: Int, in memory: borrowing VMMemory) throws(VMError.Reason) {
        bytes = try memory.readBytes(at: address, count: count)
    }

    /// Returns the four-byte integer at `offset`.
    ///
    /// - Parameter offset: The field's offset.
    /// - Returns: The value.
    func integer(_ offset: Int) -> Int32 {
        Int32(bitPattern: (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[offset + $1]) << ($1 * 8) })
    }

    /// Returns the float at `offset`.
    ///
    /// - Parameter offset: The field's offset.
    /// - Returns: The value.
    func float(_ offset: Int) -> Float { Float(bitPattern: UInt32(bitPattern: integer(offset))) }

    /// Returns the three floats at `offset`.
    ///
    /// - Parameter offset: The field's offset.
    /// - Returns: The vector.
    func vector(_ offset: Int) -> Vector3 { Vector3(float(offset), float(offset + 4), float(offset + 8)) }

    /// Stores a four-byte integer at `offset`.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - offset: The field's offset.
    mutating func set(_ value: Int32, at offset: Int) {
        for index in 0..<4 { bytes[offset + index] = UInt8(truncatingIfNeeded: value >> (index * 8)) }
    }

    /// Stores a float at `offset`.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - offset: The field's offset.
    mutating func set(_ value: Float, at offset: Int) { set(Int32(bitPattern: value.bitPattern), at: offset) }

    /// Stores three floats at `offset`.
    ///
    /// - Parameters:
    ///   - value: The vector.
    ///   - offset: The field's offset.
    mutating func set(_ value: Vector3, at offset: Int) {
        for index in 0..<3 { set(value[index], at: offset + index * 4) }
    }

    /// Stores text in a zero-padded field of `width` bytes, cut to `width - 1` bytes.
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - offset: The field's offset.
    ///   - width: The field's size.
    mutating func set(text: String, at offset: Int, width: Int) {
        let field = Array(text.gameBytes.prefix(width - 1))
        for index in 0..<width { bytes[offset + index] = index < field.count ? field[index] : 0 }
    }

    /// The goal held (`bot_goal_t`).
    var goal: BotGoal {
        typealias Layout = BotMemoryLayout.Goal
        var goal = BotGoal()
        goal.origin = vector(Layout.origin)
        goal.area = integer(Layout.area)
        goal.mins = vector(Layout.mins)
        goal.maxs = vector(Layout.maxs)
        goal.entity = integer(Layout.entity)
        goal.number = integer(Layout.number)
        goal.flags = BotGoalFlags(rawValue: integer(Layout.flags))
        goal.itemInfo = integer(Layout.item)
        return goal
    }

    /// Stores a goal (`bot_goal_t`).
    ///
    /// - Parameter goal: The goal.
    mutating func store(_ goal: BotGoal) {
        typealias Layout = BotMemoryLayout.Goal
        set(goal.origin, at: Layout.origin)
        set(goal.area, at: Layout.area)
        set(goal.mins, at: Layout.mins)
        set(goal.maxs, at: Layout.maxs)
        set(goal.entity, at: Layout.entity)
        set(goal.number, at: Layout.number)
        set(goal.flags.rawValue, at: Layout.flags)
        set(goal.itemInfo, at: Layout.item)
    }

    /// The initial move held (`bot_initmove_t`).
    var initialMove: BotInitialMove {
        typealias Layout = BotMemoryLayout.InitialMove
        var move = BotInitialMove()
        move.origin = vector(Layout.origin)
        move.velocity = vector(Layout.velocity)
        move.viewOffset = vector(Layout.viewOffset)
        move.entity = integer(Layout.entity)
        move.client = integer(Layout.client)
        move.thinkTime = float(Layout.thinkTime)
        move.presence = integer(Layout.presenceType)
        move.viewAngles = vector(Layout.viewAngles)
        move.addedFlags = BotMovementFlags(rawValue: integer(Layout.moveFlags))
        return move
    }

    /// The entity state held (`bot_entitystate_t`).
    var entityState: BotEntityState {
        typealias Layout = BotMemoryLayout.EntityState
        var state = BotEntityState()
        state.type = integer(Layout.type)
        state.flags = integer(Layout.flags)
        state.origin = vector(Layout.origin)
        state.angles = vector(Layout.angles)
        state.oldOrigin = vector(Layout.oldOrigin)
        state.mins = vector(Layout.mins)
        state.maxs = vector(Layout.maxs)
        state.groundEntity = integer(Layout.groundEntity)
        state.solid = integer(Layout.solid)
        state.modelIndex = integer(Layout.model)
        state.modelIndex2 = integer(Layout.secondModel)
        state.frame = integer(Layout.frame)
        state.event = integer(Layout.event)
        state.eventParameter = integer(Layout.eventParameter)
        state.powerups = integer(Layout.powerUps)
        state.weapon = integer(Layout.weapon)
        state.legsAnimation = integer(Layout.legsAnimation)
        state.torsoAnimation = integer(Layout.torsoAnimation)
        return state
    }

    /// Stores a move result (`bot_moveresult_t`).
    ///
    /// - Parameter result: The result.
    mutating func store(_ result: BotMoveResult) {
        typealias Layout = BotMemoryLayout.MoveResult
        set(Int32(result.isFailure ? 1 : 0), at: Layout.failure)
        set(result.type.rawValue, at: Layout.type)
        set(Int32(result.isBlocked ? 1 : 0), at: Layout.blocked)
        set(result.blockingEntity, at: Layout.blockingEntity)
        set(result.travelType, at: Layout.travelType)
        set(result.flags.rawValue, at: Layout.flags)
        set(result.weapon, at: Layout.weapon)
        set(result.movementDirection, at: Layout.moveDirection)
        set(result.idealViewAngles, at: Layout.idealViewAngles)
    }

    /// Stores a weapon's information with its projectile's (`weaponinfo_t`).
    ///
    /// - Parameter weapon: The weapon.
    mutating func store(_ weapon: WeaponInformation) {
        typealias Layout = BotMemoryLayout.WeaponInformation
        set(Int32(weapon.isValid ? 1 : 0), at: Layout.valid)
        set(weapon.number, at: Layout.number)
        set(text: weapon.name, at: Layout.name, width: 80)
        set(text: weapon.model, at: Layout.model, width: 80)
        set(weapon.level, at: Layout.level)
        set(weapon.weaponIndex, at: Layout.weaponIndex)
        set(weapon.flags.rawValue, at: Layout.flags)
        set(text: weapon.projectileName, at: Layout.projectile, width: 80)
        set(weapon.projectileCount, at: Layout.projectileCount)
        set(weapon.horizontalSpread, at: Layout.horizontalSpread)
        set(weapon.verticalSpread, at: Layout.verticalSpread)
        set(weapon.speed, at: Layout.speed)
        set(weapon.acceleration, at: Layout.acceleration)
        set(weapon.recoil, at: Layout.recoil)
        set(weapon.offset, at: Layout.offset)
        set(weapon.angleOffset, at: Layout.angleOffset)
        set(weapon.extraUpwardSpeed, at: Layout.extraUpwardSpeed)
        set(weapon.ammoAmount, at: Layout.ammunitionAmount)
        set(weapon.ammoIndex, at: Layout.ammunitionIndex)
        set(weapon.activateTime, at: Layout.activate)
        set(weapon.reloadTime, at: Layout.reload)
        set(weapon.spinUpTime, at: Layout.spinUp)
        set(weapon.spinDownTime, at: Layout.spinDown)
        store(weapon.projectile, at: Layout.projectileInformation)
    }

    /// Stores a projectile's information (`projectileinfo_t`).
    ///
    /// - Parameters:
    ///   - projectile: The projectile.
    ///   - base: Where the structure starts in these bytes.
    private mutating func store(_ projectile: ProjectileInformation, at base: Int) {
        typealias Layout = BotMemoryLayout.Projectile
        set(text: projectile.name, at: base + Layout.name, width: 80)
        set(text: projectile.model, at: base + Layout.model, width: 80)
        set(projectile.flags.rawValue, at: base + Layout.flags)
        set(projectile.gravity, at: base + Layout.gravity)
        set(projectile.damage, at: base + Layout.damage)
        set(projectile.radius, at: base + Layout.radius)
        set(projectile.visibleDamage, at: base + Layout.visibleDamage)
        set(projectile.damageType.rawValue, at: base + Layout.damageType)
        set(projectile.healthIncrease, at: base + Layout.healthIncrease)
        set(projectile.push, at: base + Layout.push)
        set(projectile.detonation, at: base + Layout.detonation)
        set(projectile.bounce, at: base + Layout.bounce)
        set(projectile.bounceFriction, at: base + Layout.bounceFriction)
        set(projectile.bounceStop, at: base + Layout.bounceStop)
    }
}
