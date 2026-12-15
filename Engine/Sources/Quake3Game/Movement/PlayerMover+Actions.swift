// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension PlayerMover {
    /// Works out the ground speed, moves the bob cycle, picks the legs animation and plays footsteps
    /// (`PM_Footsteps`).
    mutating func footsteps() {
        let velocity = move.player.velocity
        move.horizontalSpeed = (velocity.x * velocity.x + velocity.y * velocity.y).squareRoot()
        if move.player.groundEntity == GameRules.noEntity {
            if move.player[.invulnerability] != 0 { continueLegs(.legsIdleCrouched) }
            if move.waterLevel > 1 { continueLegs(.legsSwim) }
            return  // in the air the cycle holds still
        }
        let ducked = move.player.flags.contains(.ducked)
        let backwards = move.player.flags.contains(.backwardsRun)
        if move.command.forward == 0 && move.command.right == 0 {
            if move.horizontalSpeed < 5 {
                move.player.bobCycle = 0
                continueLegs(ducked ? .legsIdleCrouched : .legsIdle)
            }
            return
        }
        let bobMove: Float
        var footstep = false
        if ducked {
            bobMove = 0.5  // crouching bobs faster, and never makes a sound
            continueLegs(backwards ? .legsBackCrouched : .legsWalkCrouched)
        } else if !move.command.pressed.contains(.walking) {
            bobMove = 0.4
            continueLegs(backwards ? .legsBack : .legsRun)
            footstep = true
        } else {
            bobMove = 0.3
            continueLegs(backwards ? .legsBackWalk : .legsWalk)
        }
        let old = move.player.bobCycle
        move.player.bobCycle = Int32(truncating: Float(old) + bobMove * Float(milliseconds)) & 255
        // A footstep or a splash each time the cycle crosses a half.
        guard ((old &+ 64) ^ (move.player.bobCycle &+ 64)) & 128 != 0 else { return }
        switch move.waterLevel {
        case 0: if footstep && !move.noFootsteps { addEvent(footstepForSurface()) }
        case 1: addEvent(.footSplash)
        case 2: addEvent(.swim)
        default: break  // under water, no sound
        }
    }

    /// Plays the sounds of going into and out of water (`PM_WaterEvents`).
    mutating func waterEvents() {
        if previousWaterLevel == 0 && move.waterLevel != 0 { addEvent(.waterTouch) }
        if previousWaterLevel != 0 && move.waterLevel == 0 { addEvent(.waterLeave) }
        if previousWaterLevel != 3 && move.waterLevel == 3 { addEvent(.waterUnder) }
        if previousWaterLevel == 3 && move.waterLevel != 3 { addEvent(.waterClear) }
    }

    /// Starts putting the weapon away for `weapon`, if the player has it (`PM_BeginWeaponChange`).
    ///
    /// - Parameter weapon: The number of the weapon wanted.
    mutating func beginWeaponChange(to weapon: Int32) {
        guard weapon > Weapon.none.rawValue, weapon < Weapon.count,
            move.player[.weapons] & (1 << weapon) != 0, move.player.weaponState != WeaponState.dropping.rawValue
        else { return }
        addEvent(.changeWeapon)
        move.player.weaponState = WeaponState.dropping.rawValue
        move.player.weaponTime &+= 200
        startTorso(.torsoDrop)
    }

    /// Brings up the weapon the command asks for, or none if the player hasn't got it (`PM_FinishWeaponChange`).
    mutating func finishWeaponChange() {
        var weapon = Int32(move.command.weapon)
        if weapon >= Weapon.count || move.player[.weapons] & (1 << weapon) == 0 { weapon = Weapon.none.rawValue }
        move.player.weapon = weapon
        move.player.weaponState = WeaponState.raising.rawValue
        move.player.weaponTime &+= 250
        startTorso(.torsoRaise)
    }

    /// Holds a ready weapon (`PM_TorsoAnimation`).
    mutating func torsoAnimation() {
        guard move.player.weaponState == WeaponState.ready.rawValue else { return }
        continueTorso(move.player.weapon == Weapon.gauntlet.rawValue ? .torsoStand2 : .torsoStand)
    }

    /// Returns the item numbered `index` in ``GameItem/all``, or the empty first one for a number outside it.
    ///
    /// - Parameter index: The number from a player's statistics.
    /// - Returns: The item.
    private func item(_ index: Int32) -> GameItem {
        GameItem.all.indices.contains(Int(index)) ? GameItem.all[Int(index)] : GameItem.all[0]
    }

    /// Uses the held item, changes weapons, fires and counts the time until the next shot (`PM_Weapon`).
    mutating func runWeapon() {
        if move.player.flags.contains(.respawned) { return }  // not until every button is up
        if move.player[.team] == Team.spectator.rawValue { return }
        if move.player[.health] <= 0 {
            move.player.weapon = Weapon.none.rawValue
            return
        }
        if move.command.pressed.contains(.useHoldable) {
            if !move.player.flags.contains(.useItemHeld) {
                let held = item(move.player[.holdableItem])
                // A medkit isn't used at full health.
                if !(held.tag == HoldableItem.medkit.rawValue
                    && move.player[.health] >= move.player[.maximumHealth] &+ 25)
                {
                    move.player.flags.insert(.useItemHeld)
                    addEvent(EntityEvent(rawValue: EntityEvent.useItem0.rawValue + held.tag) ?? .useItem0)
                    move.player[.holdableItem] = 0
                }
                return
            }
        } else {
            move.player.flags.remove(.useItemHeld)
        }
        if move.player.weaponTime > 0 { move.player.weaponTime &-= milliseconds }
        // No change while firing, but changing again while lowering or raising.
        if move.player.weaponTime <= 0 || move.player.weaponState != WeaponState.firing.rawValue,
            move.player.weapon != Int32(move.command.weapon)
        {
            beginWeaponChange(to: Int32(move.command.weapon))
        }
        if move.player.weaponTime > 0 { return }
        if move.player.weaponState == WeaponState.dropping.rawValue {
            finishWeaponChange()
            return
        }
        if move.player.weaponState == WeaponState.raising.rawValue {
            move.player.weaponState = WeaponState.ready.rawValue
            startTorso(move.player.weapon == Weapon.gauntlet.rawValue ? .torsoStand2 : .torsoStand)
            return
        }
        fire()
    }

    /// Fires the weapon if attack is held, using a round (the end of `PM_Weapon`).
    private mutating func fire() {
        if !move.command.pressed.contains(.attack) {
            move.player.weaponTime = 0
            move.player.weaponState = WeaponState.ready.rawValue
            return
        }
        // The animation starts even with no rounds; the gauntlet only fires when it would hit.
        if move.player.weapon == Weapon.gauntlet.rawValue {
            if !move.gauntletHit {
                move.player.weaponTime = 0
                move.player.weaponState = WeaponState.ready.rawValue
                return
            }
            startTorso(.torsoAttack2)
        } else {
            startTorso(.torsoAttack)
        }
        move.player.weaponState = WeaponState.firing.rawValue
        let rounds = move.player[ammunitionFor: move.player.weapon]
        if rounds == 0 {
            addEvent(.noAmmunition)
            move.player.weaponTime &+= 500
            return
        }
        if rounds != -1 { move.player[ammunitionFor: move.player.weapon] = rounds &- 1 }
        addEvent(.fireWeapon)
        var addTime: Int32 =
            switch Weapon(rawValue: move.player.weapon) {
            case .lightningGun: 50
            case .shotgun: 1000
            case .machineGun, .plasmaGun: 100
            case .grenadeLauncher, .rocketLauncher: 800
            case .railgun: 1500
            case .bfg: 200
            default: 400
            }
        if move.player[.haste] != 0 { addTime = Int32(truncating: Float(addTime) / 1.3) }
        move.player.weaponTime &+= addTime
    }

    /// Starts a taunt when the gesture button is pressed (`PM_Animate`).
    mutating func animate() {
        guard move.command.pressed.contains(.gesture), move.player.torsoTimer == 0 else { return }
        startTorso(.torsoGesture)
        move.player.torsoTimer = GameRules.gestureTime
        addEvent(.taunt)
    }

    /// Counts down the movement timer and the animation timers (`PM_DropTimers`).
    mutating func dropTimers() {
        if move.player.movementTime != 0 {
            if milliseconds >= move.player.movementTime {
                move.player.flags.subtract(.timers)
                move.player.movementTime = 0
            } else {
                move.player.movementTime &-= milliseconds
            }
        }
        if move.player.legsTimer > 0 { move.player.legsTimer = max(move.player.legsTimer &- milliseconds, 0) }
        if move.player.torsoTimer > 0 { move.player.torsoTimer = max(move.player.torsoTimer &- milliseconds, 0) }
    }
}
