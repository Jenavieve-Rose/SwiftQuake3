// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Returns `true` if the snapshot's player has a weapon and ammunition for it; otherwise, `false`
    /// (`CG_WeaponSelectable`, `cg_weapons.c`).
    ///
    /// - Parameter weapon: The weapon's number, from 0 to 15.
    /// - Returns: Whether it can be chosen.
    private func isSelectable(_ weapon: Int32) -> Bool {
        guard let player = view.snapshot?.player else { return false }
        if player[ammunitionFor: weapon] == 0 { return false }
        return player[.weapons] & (1 << weapon) != 0
    }

    /// Returns `true` if a weapon command can change the weapon: there is a snapshot and the player isn't
    /// following someone; otherwise, `false`.
    private var canChangeWeapon: Bool {
        guard let player = view.snapshot?.player else { return false }
        return !player.flags.contains(.follow)
    }

    /// Chooses the next weapon the player can fire, skipping the gauntlet (`CG_NextWeapon_f`, `cg_weapons.c`).
    ///
    /// ```swift
    /// case .nextWeapon: nextWeapon()
    /// ```
    mutating func nextWeapon() {
        stepWeapon(by: 1)
    }

    /// Chooses the previous weapon the player can fire, skipping the gauntlet
    /// (`CG_PrevWeapon_f`, `cg_weapons.c`).
    mutating func previousWeapon() {
        stepWeapon(by: -1)
    }

    /// Steps through the sixteen weapon slots until one can be chosen, keeping the weapon if none can.
    ///
    /// - Parameter step: 1 to go forward, -1 to go back.
    private mutating func stepWeapon(by step: Int32) {
        guard canChangeWeapon else { return }
        screen.weaponSelectTime = view.time
        let original = view.weaponSelect
        for _ in 0..<16 {
            view.weaponSelect += step
            if view.weaponSelect == 16 { view.weaponSelect = 0 }
            if view.weaponSelect == -1 { view.weaponSelect = 15 }
            if view.weaponSelect == Weapon.gauntlet.rawValue { continue }
            if isSelectable(view.weaponSelect) { return }
        }
        view.weaponSelect = original
    }

    /// Chooses the weapon named by the command's first argument, if the player has it
    /// (`CG_Weapon_f`, `cg_weapons.c`).
    ///
    /// The weapon bar shows even when the player doesn't have the weapon, as in id.
    mutating func selectWeapon() {
        guard canChangeWeapon, let player = view.snapshot?.player else { return }
        let number = argument(1).bytecodeInteger
        if number < 1 || number > 15 { return }
        screen.weaponSelectTime = view.time
        if player[.weapons] & (1 << number) == 0 { return }
        view.weaponSelect = number
    }

    /// Chooses the best weapon the player can fire, after running out of ammunition
    /// (`CG_OutOfAmmoChange`, `cg_weapons.c`).
    mutating func outOfAmmunitionChange() {
        screen.weaponSelectTime = view.time
        for weapon in stride(from: Int32(15), to: 0, by: -1) where isSelectable(weapon) {
            view.weaponSelect = weapon
            return
        }
    }

    /// Plays a weapon's firing sound and throws its shells, and starts its muzzle flash
    /// (`CG_FireWeapon`, `cg_weapons.c`).
    ///
    /// - Parameter slot: The firing entity's slot in ``entities``.
    /// - Throws: `EngineError.drop(_:)` when the weapon's number is too large, or `EngineError` from the brass.
    mutating func fireWeapon(slot: Int) throws(EngineError) {
        let state = entities[slot].currentState
        if state.weapon == Weapon.none.rawValue { return }
        if state.weapon >= Weapon.count { throw error("CG_FireWeapon: ent->weapon >= WP_NUM_WEAPONS") }
        let weapon = weapons[Int(state.weapon)]
        entities[slot].muzzleFlashTime = view.time
        if state.weapon == Weapon.lightningGun.rawValue, entities[slot].player.isLightningFiring { return }
        if state.powerups & (1 << Powerup.quad.rawValue) != 0 {
            services.startSound(
                level.media.sounds.quadSound, at: nil, entity: state.number, channel: SoundChannel.item.rawValue)
        }
        let count = Int32(weapon.flashSounds.firstIndex(of: 0) ?? weapon.flashSounds.count)
        if count > 0 {
            let pick = Int(random.next() % count)
            if weapon.flashSounds[pick] != 0 {
                services.startSound(
                    weapon.flashSounds[pick], at: nil, entity: state.number, channel: SoundChannel.weapon.rawValue)
            }
        }
        if weapon.brass != .none, variable(.brassTime).integer > 0 { try ejectBrass(weapon.brass, slot: slot) }
    }
}
