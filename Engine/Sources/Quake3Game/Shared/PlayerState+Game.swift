// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Networking

extension PlayerState {
    /// The kind of movement, or `nil` for a number that names none (`pm_type`).
    public var movement: MovementType? {
        get { MovementType(rawValue: movementType) }
        set { movementType = newValue?.rawValue ?? movementType }
    }

    /// The flags of the movement (`pm_flags`).
    public var flags: MovementFlags {
        get { MovementFlags(rawValue: movementFlags) }
        set { movementFlags = newValue.rawValue }
    }

    /// The flags shown about the player (`eFlags`).
    public var effects: EntityFlags {
        get { EntityFlags(rawValue: entityFlags) }
        set { entityFlags = newValue.rawValue }
    }

    /// What the weapon is doing, or `nil` for a number that names nothing (`weaponstate`).
    public var weaponStatus: WeaponState? {
        get { WeaponState(rawValue: weaponState) }
        set { weaponState = newValue?.rawValue ?? weaponState }
    }

    /// Accesses one of the player's statistics (`stats`).
    ///
    /// ```swift
    /// player[.health] -= 10
    /// ```
    ///
    /// - Parameter statistic: The slot.
    public subscript(statistic: PlayerStatistic) -> Int32 {
        get { statistics[statistic.rawValue] }
        set { statistics[statistic.rawValue] = newValue }
    }

    /// Accesses one of the statistics that outlast a life (`persistant`).
    ///
    /// - Parameter statistic: The slot.
    public subscript(statistic: PersistentStatistic) -> Int32 {
        get { persistent[statistic.rawValue] }
        set { persistent[statistic.rawValue] = newValue }
    }

    /// Accesses the server time when a powerup ends, or 0 when the player hasn't got it (`powerups`).
    ///
    /// - Parameter powerup: The powerup.
    public subscript(powerup: Powerup) -> Int32 {
        get { powerups[powerup.rawValue] }
        set { powerups[powerup.rawValue] = newValue }
    }

    /// Accesses the rounds left for the weapon numbered `weapon`, or 0 for a number outside the 16 slots (`ammo`).
    ///
    /// The bytecode reads past the array for such a number; nothing the game sends can make one.
    ///
    /// - Parameter weapon: The weapon's number.
    public subscript(ammunitionFor weapon: Int32) -> Int32 {
        get { (0..<16).contains(weapon) ? ammunition[Int(weapon)] : 0 }
        set { if (0..<16).contains(weapon) { ammunition[Int(weapon)] = newValue } }
    }

    /// Adds an event that the player's own client predicts (`BG_AddPredictableEventToPlayerstate`, `bg_misc.c`).
    ///
    /// The state keeps the last two, in turn by ``Quake3Networking/PlayerState/eventSequence``; turning the
    /// player into an entity sends them.
    ///
    /// ```swift
    /// player.addPredictableEvent(.jumpPad, parameter: 1)
    /// ```
    ///
    /// - Parameters:
    ///   - event: The event.
    ///   - parameter: What goes with it, such as which jump pad sound to play.
    public mutating func addPredictableEvent(_ event: EntityEvent, parameter: Int32 = 0) {
        let slot = Int(eventSequence & (GameRules.playerEventCount - 1))
        events[slot] = event.rawValue
        eventParameters[slot] = parameter
        eventSequence &+= 1
    }
}

extension UserCommand {
    /// The buttons the command holds (`buttons`).
    public var pressed: CommandButtons {
        get { CommandButtons(rawValue: buttons) }
        set { buttons = newValue.rawValue }
    }
}

extension Trajectory {
    /// The way the trajectory moves, or `nil` for a number that names none (`trType`).
    public var motion: TrajectoryKind? {
        get { TrajectoryKind(rawValue: kind) }
        set { kind = newValue?.rawValue ?? kind }
    }
}
