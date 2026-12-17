// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Foundation
import Quake3TestSupport

extension GoalReplay {
    /// Runs a step that reaches the weapons.
    ///
    /// - Parameter step: The step.
    /// - Returns: `true` if the verb belongs to the weapons; otherwise, `false`.
    mutating func runWeaponStep(_ step: ReferenceTrace.Step) -> Bool {
        let handle = IntelligenceReplay.integer(step.field(0))
        switch step.verb {
        case "weaponinfo":
            for number in Int32(0)..<32 {
                let information = library.weaponInformation(handle, weapon: number, world: engine)
                writeWeapon(number, information ?? WeaponInformation())
            }
        case "fightweapon":
            draws = AASDraws(seed: IntelligenceReplay.integer(step.field(1)))
            for _ in 0..<IntelligenceReplay.integer(step.field(2)) {
                let inventory = drawInventory()
                write("fightweapon", String(library.chooseBestFightWeapon(handle, inventory: inventory, world: engine)))
            }
        default: return false
        }
        return true
    }

    /// Writes every field of a weapon's description and of its projectile's, as the harness's `WriteWeapon`
    /// writes id's `weaponinfo_t`.
    ///
    /// - Parameters:
    ///   - number: The weapon's number asked for.
    ///   - weapon: The description the library gave, or an empty one where it left the game's copy alone.
    private mutating func writeWeapon(_ number: Int32, _ weapon: WeaponInformation) {
        let projectile = weapon.projectile
        write(
            "weaponinfo", String(number), "\(weapon.isValid ? 1 : 0) \(weapon.number)", weapon.name, weapon.model,
            "\(weapon.level) \(weapon.weaponIndex) \(weapon.flags.rawValue)", weapon.projectileName,
            String(weapon.projectileCount),
            [weapon.horizontalSpread, weapon.verticalSpread, weapon.speed, weapon.acceleration].spacedBits,
            weapon.recoil.spacedBits, weapon.offset.spacedBits, weapon.angleOffset.spacedBits,
            [weapon.extraUpwardSpeed].spacedBits, "\(weapon.ammoAmount) \(weapon.ammoIndex)",
            [weapon.activateTime, weapon.reloadTime, weapon.spinUpTime, weapon.spinDownTime].spacedBits,
            projectile.name, projectile.model, String(projectile.flags.rawValue), [projectile.gravity].spacedBits,
            String(projectile.damage), [projectile.radius].spacedBits,
            "\(projectile.visibleDamage) \(projectile.damageType.rawValue) \(projectile.healthIncrease)",
            [
                projectile.push, projectile.detonation, projectile.bounce, projectile.bounceFriction,
                projectile.bounceStop,
            ]
            .spacedBits)
    }
}
