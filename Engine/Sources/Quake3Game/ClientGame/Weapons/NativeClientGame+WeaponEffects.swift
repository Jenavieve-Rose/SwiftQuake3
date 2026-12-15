// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeClientGame {
    /// Loads the sounds, lights, trails and effects of one weapon, the `switch` of `CG_RegisterWeapon`.
    ///
    /// - Parameters:
    ///   - weapon: The weapon, or `nil` for a number no weapon has.
    ///   - information: The weapon's media.
    /// - Throws: `EngineError` when a sound can't be registered.
    mutating func registerWeaponEffects(
        _ weapon: Weapon?, into information: inout WeaponInformation
    ) throws(EngineError) {
        switch weapon {
        case .gauntlet: try registerGauntletEffects(into: &information)
        case .lightningGun: try registerLightningGunEffects(into: &information)
        case .grapplingHook: try registerGrapplingHookEffects(into: &information)
        case .machineGun: try registerMachineGunEffects(into: &information)
        case .shotgun: try registerShotgunEffects(into: &information)
        case .rocketLauncher: try registerRocketLauncherEffects(into: &information)
        case .grenadeLauncher: try registerGrenadeLauncherEffects(into: &information)
        case .plasmaGun: try registerPlasmaGunEffects(into: &information)
        case .railgun: try registerRailgunEffects(into: &information)
        case .bfg: try registerBFGEffects(into: &information)
        case .some(.none), nil: try registerOtherWeaponEffects(into: &information)
        }
    }

    /// Loads the sounds, lights, trails and effects of the gauntlet.
    ///
    /// - Parameter information: The weapon's media.
    /// - Throws: `EngineError` when a sound can't be registered.
    private mutating func registerGauntletEffects(into information: inout WeaponInformation) throws(EngineError) {
        let blue = Self.blueFlashColour
        information.flashLightColour = blue
        information.firingSound = try sound("sound/weapons/melee/fstrun.wav")
        information.flashSounds[0] = try sound("sound/weapons/melee/fstatck.wav")
    }

    /// Loads the sounds, lights, trails and effects of the lightning gun.
    ///
    /// - Parameter information: The weapon's media.
    /// - Throws: `EngineError` when a sound can't be registered.
    private mutating func registerLightningGunEffects(into information: inout WeaponInformation) throws(EngineError) {
        let blue = Self.blueFlashColour
        information.flashLightColour = blue
        information.readySound = try sound("sound/weapons/melee/fsthum.wav")
        information.firingSound = try sound("sound/weapons/lightning/lg_hum.wav")
        information.flashSounds[0] = try sound("sound/weapons/lightning/lg_fire.wav")
        level.media.shaders.lightningShader = shader("lightningBoltNew")
        level.media.models.lightningExplosionModel = model("models/weaphits/crackle.md3")
        level.media.sounds.lightningHit1Sound = try sound("sound/weapons/lightning/lg_hit.wav")
        level.media.sounds.lightningHit2Sound = try sound("sound/weapons/lightning/lg_hit2.wav")
        level.media.sounds.lightningHit3Sound = try sound("sound/weapons/lightning/lg_hit3.wav")
    }

    /// Loads the sounds, lights, trails and effects of the grappling hook.
    ///
    /// - Parameter information: The weapon's media.
    /// - Throws: `EngineError` when a sound can't be registered.
    private mutating func registerGrapplingHookEffects(into information: inout WeaponInformation) throws(EngineError) {
        let blue = Self.blueFlashColour
        information.flashLightColour = blue
        information.missileModel = model("models/ammo/rocket/rocket.md3")
        information.missileTrail = .grapple
        information.missileLight = 200
        information.trailTime = 2000
        information.trailRadius = 64
        information.missileLightColour = Vector3(1, 0.75, 0)
        information.readySound = try sound("sound/weapons/melee/fsthum.wav")
        information.firingSound = try sound("sound/weapons/melee/fstrun.wav")
    }

    /// Loads the sounds, lights, trails and effects of the machine gun.
    ///
    /// - Parameter information: The weapon's media.
    /// - Throws: `EngineError` when a sound can't be registered.
    private mutating func registerMachineGunEffects(into information: inout WeaponInformation) throws(EngineError) {
        information.flashLightColour = Vector3(1, 1, 0)
        for index in 0..<4 {
            information.flashSounds[index] = try sound("sound/weapons/machinegun/machgf\(index + 1)b.wav")
        }
        information.brass = .machineGun
        level.media.shaders.bulletExplosionShader = shader("bulletExplosion")
    }

    /// Loads the sounds, lights, trails and effects of the shotgun.
    ///
    /// - Parameter information: The weapon's media.
    /// - Throws: `EngineError` when a sound can't be registered.
    private mutating func registerShotgunEffects(into information: inout WeaponInformation) throws(EngineError) {
        information.flashLightColour = Vector3(1, 1, 0)
        information.flashSounds[0] = try sound("sound/weapons/shotgun/sshotf1b.wav")
        information.brass = .shotgun
    }

    /// Loads the sounds, lights, trails and effects of the rocket launcher.
    ///
    /// - Parameter information: The weapon's media.
    /// - Throws: `EngineError` when a sound can't be registered.
    private mutating func registerRocketLauncherEffects(into information: inout WeaponInformation) throws(EngineError) {
        information.missileModel = model("models/ammo/rocket/rocket.md3")
        information.missileSound = try sound("sound/weapons/rocket/rockfly.wav")
        information.missileTrail = .rocket
        information.missileLight = 200
        information.trailTime = 2000
        information.trailRadius = 64
        information.missileLightColour = Vector3(1, 0.75, 0)
        information.flashLightColour = Vector3(1, 0.75, 0)
        information.flashSounds[0] = try sound("sound/weapons/rocket/rocklf1a.wav")
        level.media.shaders.rocketExplosionShader = shader("rocketExplosion")
    }

    /// Loads the sounds, lights, trails and effects of the grenade launcher.
    ///
    /// - Parameter information: The weapon's media.
    /// - Throws: `EngineError` when a sound can't be registered.
    private mutating func registerGrenadeLauncherEffects(into information: inout WeaponInformation) throws(EngineError)
    {
        information.missileModel = model("models/ammo/grenade1.md3")
        information.missileTrail = .grenade
        information.trailTime = 700
        information.trailRadius = 32
        information.flashLightColour = Vector3(1, 0.70, 0)
        information.flashSounds[0] = try sound("sound/weapons/grenade/grenlf1a.wav")
        level.media.shaders.grenadeExplosionShader = shader("grenadeExplosion")
    }

    /// Loads the sounds, lights, trails and effects of the plasma gun.
    ///
    /// - Parameter information: The weapon's media.
    /// - Throws: `EngineError` when a sound can't be registered.
    private mutating func registerPlasmaGunEffects(into information: inout WeaponInformation) throws(EngineError) {
        let blue = Self.blueFlashColour
        information.missileTrail = .plasma
        information.missileSound = try sound("sound/weapons/plasma/lasfly.wav")
        information.flashLightColour = blue
        information.flashSounds[0] = try sound("sound/weapons/plasma/hyprbf1a.wav")
        level.media.shaders.plasmaExplosionShader = shader("plasmaExplosion")
        level.media.shaders.railRingsShader = shader("railDisc")
    }

    /// Loads the sounds, lights, trails and effects of the railgun.
    ///
    /// - Parameter information: The weapon's media.
    /// - Throws: `EngineError` when a sound can't be registered.
    private mutating func registerRailgunEffects(into information: inout WeaponInformation) throws(EngineError) {
        information.readySound = try sound("sound/weapons/railgun/rg_hum.wav")
        information.flashLightColour = Vector3(1, 0.5, 0)
        information.flashSounds[0] = try sound("sound/weapons/railgun/railgf1a.wav")
        level.media.shaders.railExplosionShader = shader("railExplosion")
        level.media.shaders.railRingsShader = shader("railDisc")
        level.media.shaders.railCoreShader = shader("railCore")
    }

    /// Loads the sounds, lights, trails and effects of the BFG.
    ///
    /// - Parameter information: The weapon's media.
    /// - Throws: `EngineError` when a sound can't be registered.
    private mutating func registerBFGEffects(into information: inout WeaponInformation) throws(EngineError) {
        information.readySound = try sound("sound/weapons/bfg/bfg_hum.wav")
        information.flashLightColour = Vector3(1, 0.7, 1)
        information.flashSounds[0] = try sound("sound/weapons/bfg/bfg_fire.wav")
        level.media.shaders.bfgExplosionShader = shader("bfgExplosion")
        information.missileModel = model("models/weaphits/bfg.md3")
        information.missileSound = try sound("sound/weapons/rocket/rockfly.wav")
    }

    /// Loads the sounds, lights, trails and effects of a number no weapon has, as `default` does.
    ///
    /// - Parameter information: The weapon's media.
    /// - Throws: `EngineError` when a sound can't be registered.
    private mutating func registerOtherWeaponEffects(into information: inout WeaponInformation) throws(EngineError) {
        information.flashLightColour = Vector3(1, 1, 1)
        information.flashSounds[0] = try sound("sound/weapons/rocket/rocklf1a.wav")
    }

    /// The colour of the flash of the gauntlet, the lightning gun, the grappling hook and the plasma gun.
    private static let blueFlashColour = Vector3(0.6, 0.6, 1)
}
