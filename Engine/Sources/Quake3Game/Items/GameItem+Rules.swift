// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
public import Quake3Networking

extension GameItem {
    /// Returns the place in ``all`` of the item for a powerup or a flag (`BG_FindItemForPowerup`, `bg_misc.c`).
    ///
    /// - Parameter powerup: The powerup.
    /// - Returns: The index, or `nil` when the base game has no such item.
    public static func index(granting powerup: Powerup) -> Int? {
        all.firstIndex {
            [.powerup, .team, .persistentPowerup].contains($0.kind) && $0.tag == Int32(powerup.rawValue)
        }
    }

    /// Returns the place in ``all`` of a held item (`BG_FindItemForHoldable`, `bg_misc.c`).
    ///
    /// id stops the game when there is none; the port returns `nil`.
    ///
    /// - Parameter holdable: The held item.
    /// - Returns: The index, or `nil` when the base game has no such item.
    public static func index(holding holdable: HoldableItem) -> Int? {
        all.firstIndex { $0.kind == .holdable && $0.tag == holdable.rawValue }
    }

    /// Returns the place in ``all`` of a weapon (`BG_FindItemForWeapon`, `bg_misc.c`).
    ///
    /// id stops the game when there is none; the port returns `nil`.
    ///
    /// - Parameter weapon: The weapon.
    /// - Returns: The index, or `nil` for ``Weapon/none``.
    public static func index(arming weapon: Weapon) -> Int? {
        all.indices.dropFirst().first { all[$0].kind == .weapon && all[$0].tag == weapon.rawValue }
    }

    /// Returns the place in ``all`` of the item with a pickup name, ignoring case (`BG_FindItem`, `bg_misc.c`).
    ///
    /// ```swift
    /// GameItem.index(named: "rocket launcher")  // 12
    /// ```
    ///
    /// - Parameter pickupName: The name, as the `give` command takes it.
    /// - Returns: The index, or `nil` when no item has the name.
    public static func index(named pickupName: String) -> Int? {
        let wanted = pickupName.gameBytes.map(Self.lowercased)
        return all.indices.dropFirst().first { all[$0].pickupName?.gameBytes.map(Self.lowercased) == wanted }
    }

    /// Returns `byte` with an ASCII capital made small, as `Q_stricmp` compares.
    ///
    /// - Parameter byte: The byte.
    /// - Returns: The byte, lower case.
    private static func lowercased(_ byte: UInt8) -> UInt8 { (65...90).contains(byte) ? byte + 32 : byte }

    /// Returns `true` if a player may pick up the item an entity shows; otherwise, `false`
    /// (`BG_CanItemBeGrabbed`, `bg_misc.c`).
    ///
    /// The server and the client's prediction must agree on this. Ammunition stops at 200 rounds, armour at twice
    /// the most health; health stops at the most, but small and mega health at twice it. In capture the flag a
    /// player takes the other team's flag, and their own only when it was dropped or to score.
    ///
    /// ```swift
    /// if GameItem.canBeGrabbed(item.state, by: player, in: GameType.captureTheFlag.rawValue) { pickUp() }
    /// ```
    ///
    /// - Parameters:
    ///   - entity: The item's entity: its `modelIndex` names the item, and its `modelIndex2` is set when it was
    ///     dropped.
    ///   - player: The player.
    ///   - gameType: The raw value of the match's ``GameType``.
    /// - Returns: Whether the player may take it; `false` for a model index outside the list, where id stops the
    ///   game.
    public static func canBeGrabbed(_ entity: EntityState, by player: PlayerState, in gameType: Int32) -> Bool {
        guard entity.modelIndex >= 1, Int(entity.modelIndex) < all.count else { return false }
        let item = all[Int(entity.modelIndex)]
        switch item.kind {
        case .weapon, .powerup:
            return true
        case .ammunition:
            return player[ammunitionFor: item.tag] < 200
        case .armour:
            return player[.armour] < player[.maximumHealth] &* 2
        case .health:
            let limit =
                item.quantity == 5 || item.quantity == 100 ? player[.maximumHealth] &* 2 : player[.maximumHealth]
            return player[.health] < limit
        case .team:
            return gameType == GameType.captureTheFlag.rawValue && takesFlag(item.tag, entity: entity, player: player)
        case .holdable:
            return player[.holdableItem] == 0  // one at a time
        case .bad, .persistentPowerup:
            return false
        }
    }

    /// Returns `true` if a player in capture the flag may take a flag; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - flag: The raw value of the flag's ``Powerup``.
    ///   - entity: The flag's entity, whose `modelIndex2` is set when it was dropped.
    ///   - player: The player.
    /// - Returns: Whether the flag is the other team's, or the player's own away from its base or carried to it.
    private static func takesFlag(_ flag: Int32, entity: EntityState, player: PlayerState) -> Bool {
        let (own, other): (Powerup, Powerup)
        switch player[.team] {
        case Team.red.rawValue: (own, other) = (.redFlag, .blueFlag)
        case Team.blue.rawValue: (own, other) = (.blueFlag, .redFlag)
        default: return false
        }
        if flag == Int32(other.rawValue) { return true }
        return flag == Int32(own.rawValue) && (entity.modelIndex2 != 0 || player[other] != 0)
    }

    /// Returns `true` if a player is near enough to an item to take it, a little more generous than the boxes
    /// (`BG_PlayerTouchesItem`, `bg_misc.c`).
    ///
    /// - Parameters:
    ///   - player: The player; crouching makes no difference.
    ///   - entity: The item's entity.
    ///   - time: The time to find the item's place at, in milliseconds.
    /// - Returns: Whether the player is within 44 units ahead and 50 behind on x, and 36 on y and z.
    public static func isTouched(by player: PlayerState, entity: EntityState, at time: Int32) -> Bool {
        let offset = player.origin - entity.position.position(at: time)
        return
            !(offset.x > 44 || offset.x < -50 || offset.y > 36 || offset.y < -36 || offset.z > 36
            || offset.z < -36)
    }
}
