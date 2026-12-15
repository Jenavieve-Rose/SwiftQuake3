// SPDX-License-Identifier: GPL-2.0-or-later

/// The handles of the shaders the native `cgame` module loads for itself (the shaders of `cgMedia_t`, `cg_local.h`).
///
/// ``NativeClientGame`` fills them at `CG_Init` (`CG_RegisterGraphics`, `cg_main.c`) and, for the weapon effects,
/// when a weapon is first seen (`CG_RegisterWeapon`, `cg_weapons.c`). A handle that was never loaded is 0, which
/// the renderer draws with its default shader. Each comment names the `cgMedia_t` field.
///
/// ```swift
/// media.shaders.whiteShader = services.registerShader("white", hasMipmaps: true)
/// ```
struct MediaShaders: Sendable {
    /// The handle of the `icons/iconr_yellow` shader (`armorIcon`).
    var armourIcon: Int32 = 0

    /// The handle of the `gfx/2d/backtile` shader (`backTileShader`).
    var backTileShader: Int32 = 0

    /// The handle of the `sprites/balloon3` shader (`balloonShader`).
    var balloonShader: Int32 = 0

    /// The handle of the `powerups/battleSuit` shader (`battleSuitShader`).
    var battleSuitShader: Int32 = 0

    /// The handle of the `powerups/battleWeapon` shader (`battleWeaponShader`).
    var battleWeaponShader: Int32 = 0

    /// The handle of the `bfgExplosion` shader (`bfgExplosionShader`).
    var bfgExplosionShader: Int32 = 0

    /// The handle of the `bloodExplosion` shader (`bloodExplosionShader`).
    var bloodExplosionShader: Int32 = 0

    /// The handle of the `bloodMark` shader (`bloodMarkShader`).
    var bloodMarkShader: Int32 = 0

    /// The handle of the `bloodTrail` shader (`bloodTrailShader`).
    var bloodTrailShader: Int32 = 0

    /// The handle of the `icons/skull_blue` shader (`blueCubeIcon`).
    var blueCubeIcon: Int32 = 0

    /// The handle of the `bulletExplosion` shader (`bulletExplosionShader`).
    var bulletExplosionShader: Int32 = 0

    /// The handle of the `gfx/damage/bullet_mrk` shader (`bulletMarkShader`).
    var bulletMarkShader: Int32 = 0

    /// The handle of the `gfx/damage/burn_med_mrk` shader (`burnMarkShader`).
    var burnMarkShader: Int32 = 0

    /// The handle of the `menu/art/font1_prop.tga` shader (`charsetProp`).
    var proportionalCharactersShader: Int32 = 0

    /// The handle of the `menu/art/font2_prop.tga` shader (`charsetPropB`).
    var proportionalBigShader: Int32 = 0

    /// The handle of the `menu/art/font1_prop_glo.tga` shader (`charsetPropGlow`).
    var proportionalGlowShader: Int32 = 0

    /// The handle of the `gfx/2d/bigchars` shader (`charsetShader`).
    var charactersShader: Int32 = 0

    /// The handle of the `disconnected` shader (`connectionShader`).
    var connectionShader: Int32 = 0

    /// The handle of the `gfx/2d/defer.tga` shader (`deferShader`).
    var deferShader: Int32 = 0

    /// The handle of the `gfx/damage/plasma_mrk` shader (`energyMarkShader`).
    var energyMarkShader: Int32 = 0

    /// The handle of the `sprites/foe` shader (`friendShader`).
    var friendShader: Int32 = 0

    /// The handle of the `grenadeExplosion` shader (`grenadeExplosionShader`).
    var grenadeExplosionShader: Int32 = 0

    /// The handle of the `hasteSmokePuff` shader (`hastePuffShader`).
    var hastePuffShader: Int32 = 0

    /// The handle of the `gfx/damage/hole_lg_mrk` shader (`holeMarkShader`).
    var holeMarkShader: Int32 = 0

    /// The handle of the `powerups/invisibility` shader (`invisShader`).
    var invisibilityShader: Int32 = 0

    /// The handle of the `lagometer` shader (`lagometerShader`).
    var lagometerShader: Int32 = 0

    /// The handle of the `lightningBoltNew` shader (`lightningShader`).
    var lightningShader: Int32 = 0

    /// The handle of the `medal_assist` shader (`medalAssist`).
    var medalAssist: Int32 = 0

    /// The handle of the `medal_capture` shader (`medalCapture`).
    var medalCapture: Int32 = 0

    /// The handle of the `medal_defend` shader (`medalDefend`).
    var medalDefend: Int32 = 0

    /// The handle of the `medal_excellent` shader (`medalExcellent`).
    var medalExcellent: Int32 = 0

    /// The handle of the `medal_gauntlet` shader (`medalGauntlet`).
    var medalGauntlet: Int32 = 0

    /// The handle of the `medal_impressive` shader (`medalImpressive`).
    var medalImpressive: Int32 = 0

    /// The handle of the `icons/noammo` shader (`noammoShader`).
    var noAmmunitionShader: Int32 = 0

    /// The handle of the `sprites/plasma1` shader (`plasmaBallShader`).
    var plasmaBallShader: Int32 = 0

    /// The handle of the `plasmaExplosion` shader (`plasmaExplosionShader`).
    var plasmaExplosionShader: Int32 = 0

    /// The handle of the `powerups/quad` shader (`quadShader`).
    var quadShader: Int32 = 0

    /// The handle of the `powerups/quadWeapon` shader (`quadWeaponShader`).
    var quadWeaponShader: Int32 = 0

    /// The handle of the `railCore` shader (`railCoreShader`).
    var railCoreShader: Int32 = 0

    /// The handle of the `railExplosion` shader (`railExplosionShader`).
    var railExplosionShader: Int32 = 0

    /// The handle of the `railDisc` shader (`railRingsShader`).
    var railRingsShader: Int32 = 0

    /// The handle of the `icons/skull_red` shader (`redCubeIcon`).
    var redCubeIcon: Int32 = 0

    /// The handle of the `powerups/blueflag` shader (`redQuadShader`).
    var redQuadShader: Int32 = 0

    /// The handle of the `powerups/regen` shader (`regenShader`).
    var regenShader: Int32 = 0

    /// The handle of the `rocketExplosion` shader (`rocketExplosionShader`).
    var rocketExplosionShader: Int32 = 0

    /// The handle of the `menu/tab/name.tga` shader (`scoreboardName`).
    var scoreboardName: Int32 = 0

    /// The handle of the `menu/tab/ping.tga` shader (`scoreboardPing`).
    var scoreboardPing: Int32 = 0

    /// The handle of the `menu/tab/score.tga` shader (`scoreboardScore`).
    var scoreboardScore: Int32 = 0

    /// The handle of the `menu/tab/time.tga` shader (`scoreboardTime`).
    var scoreboardTime: Int32 = 0

    /// The handle of the `gfx/2d/select` shader (`selectShader`).
    var selectShader: Int32 = 0

    /// The handle of the `markShadow` shader (`shadowMarkShader`).
    var shadowMarkShader: Int32 = 0

    /// The handle of the `shotgunSmokePuff` shader (`shotgunSmokePuffShader`).
    var shotgunSmokePuffShader: Int32 = 0

    /// The handle of the `smokePuffRagePro` shader (`smokePuffRageProShader`).
    var smokePuffRageProShader: Int32 = 0

    /// The handle of the `smokePuff` shader (`smokePuffShader`).
    var smokePuffShader: Int32 = 0

    /// The handle of the `gfx/2d/colorbar.tga` shader (`teamStatusBar`).
    var teamStatusBar: Int32 = 0

    /// The handle of the `teleportEffect` shader (`teleportEffectShader`).
    var teleportEffectShader: Int32 = 0

    /// The handle of the `gfx/misc/tracer` shader (`tracerShader`).
    var tracerShader: Int32 = 0

    /// The handle of the `viewBloodBlend` shader (`viewBloodShader`).
    var viewBloodShader: Int32 = 0

    /// The handle of the `wake` shader (`wakeMarkShader`).
    var wakeMarkShader: Int32 = 0

    /// The handle of the `waterBubble` shader (`waterBubbleShader`).
    var waterBubbleShader: Int32 = 0

    /// The handle of the `white` shader (`whiteShader`).
    var whiteShader: Int32 = 0

    /// The handles of the status bar's digits 0 to 9 and its minus sign (`numberShaders`).
    var numbers = [Int32](repeating: 0, count: 11)

    /// The handles of the five bot skill icons, from the easiest (`botSkillShaders`).
    var botSkills = [Int32](repeating: 0, count: 5)

    /// The handles of the ten crosshairs, `gfx/2d/crosshaira` to `gfx/2d/crosshairj` (`crosshairShader`).
    var crosshairs = [Int32](repeating: 0, count: 10)

    /// The handles of the red flag's status icons: at base, taken and dropped (`redFlagShader`).
    var redFlags = [Int32](repeating: 0, count: 3)

    /// The handles of the blue flag's status icons: at base, taken and dropped (`blueFlagShader`).
    var blueFlags = [Int32](repeating: 0, count: 3)
}
