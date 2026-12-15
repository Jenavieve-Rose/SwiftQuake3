// SPDX-License-Identifier: GPL-2.0-or-later

/// The handles of the models the native `cgame` module loads for itself (the models of `cgMedia_t`, `cg_local.h`).
///
/// ``NativeClientGame`` fills them at `CG_Init` (`CG_RegisterGraphics`, `cg_main.c`) and, for the weapon effects,
/// when a weapon is first seen (`CG_RegisterWeapon`, `cg_weapons.c`). A handle that was never loaded is 0, which
/// draws nothing. Each comment names the `cgMedia_t` field.
///
/// ```swift
/// media.models.gibSkull = services.registerModel("models/gibs/skull.md3")
/// ```
struct MediaModels: Sendable {
    /// The handle of the `models/powerups/armor/armor_yel.md3` model (`armorModel`).
    var armourModel: Int32 = 0

    /// The handle of the `models/powerups/orb/b_orb.md3` model (`blueCubeModel`).
    var blueCubeModel: Int32 = 0

    /// The handle of the `models/flags/b_flag.md3` model (`blueFlagModel`).
    var blueFlagModel: Int32 = 0

    /// The handle of the `models/weaphits/bullet.md3` model (`bulletFlashModel`).
    var bulletFlashModel: Int32 = 0

    /// The handle of the `models/weaphits/boom01.md3` model (`dishFlashModel`).
    var dishFlashModel: Int32 = 0

    /// The handle of the `models/gibs/abdomen.md3` model (`gibAbdomen`).
    var gibAbdomen: Int32 = 0

    /// The handle of the `models/gibs/arm.md3` model (`gibArm`).
    var gibArm: Int32 = 0

    /// The handle of the `models/gibs/brain.md3` model (`gibBrain`).
    var gibBrain: Int32 = 0

    /// The handle of the `models/gibs/chest.md3` model (`gibChest`).
    var gibChest: Int32 = 0

    /// The handle of the `models/gibs/fist.md3` model (`gibFist`).
    var gibFist: Int32 = 0

    /// The handle of the `models/gibs/foot.md3` model (`gibFoot`).
    var gibFoot: Int32 = 0

    /// The handle of the `models/gibs/forearm.md3` model (`gibForearm`).
    var gibForearm: Int32 = 0

    /// The handle of the `models/gibs/intestine.md3` model (`gibIntestine`).
    var gibIntestine: Int32 = 0

    /// The handle of the `models/gibs/leg.md3` model (`gibLeg`).
    var gibLeg: Int32 = 0

    /// The handle of the `models/gibs/skull.md3` model (`gibSkull`).
    var gibSkull: Int32 = 0

    /// The handle of the `models/powerups/shield/shield.md3` model (`invulnerabilityPowerupModel`).
    var invulnerabilityPowerupModel: Int32 = 0

    /// The handle of the `models/weaphits/crackle.md3` model (`lightningExplosionModel`).
    var lightningExplosionModel: Int32 = 0

    /// The handle of the `models/weapons2/shells/m_shell.md3` model (`machinegunBrassModel`).
    var machinegunBrassModel: Int32 = 0

    /// The handle of the `models/powerups/orb/r_orb.md3` model (`redCubeModel`).
    var redCubeModel: Int32 = 0

    /// The handle of the `models/flags/r_flag.md3` model (`redFlagModel`).
    var redFlagModel: Int32 = 0

    /// The handle of the `models/weaphits/ring02.md3` model (`ringFlashModel`).
    var ringFlashModel: Int32 = 0

    /// The handle of the `models/weapons2/shells/s_shell.md3` model (`shotgunBrassModel`).
    var shotgunBrassModel: Int32 = 0

    /// The handle of the `models/weapons2/shells/s_shell.md3` model (`smoke2`).
    var smokeShellModel: Int32 = 0

    /// The handle of the `models/misc/telep.md3` model (`teleportEffectModel`).
    var teleportEffectModel: Int32 = 0

    /// The handle of the flag pole, which baseq3 never loads (`flagPoleModel`).
    var flagPoleModel: Int32 = 0

    /// The handle of the waving flag, which baseq3 never loads (`flagFlapModel`).
    var flagFlapModel: Int32 = 0

    /// The handle of the neutral flag, which baseq3 never loads (`neutralFlagModel`).
    var neutralFlagModel: Int32 = 0

    /// The handle of the red flag's base, which baseq3 never loads (`redFlagBaseModel`).
    var redFlagBaseModel: Int32 = 0

    /// The handle of the blue flag's base, which baseq3 never loads (`blueFlagBaseModel`).
    var blueFlagBaseModel: Int32 = 0

    /// The handle of the neutral flag's base, which baseq3 never loads (`neutralFlagBaseModel`).
    var neutralFlagBaseModel: Int32 = 0

    /// The handle of the red waving flag's skin, which baseq3 never loads (`redFlagFlapSkin`).
    var redFlagFlapSkin: Int32 = 0

    /// The handle of the blue waving flag's skin, which baseq3 never loads (`blueFlagFlapSkin`).
    var blueFlagFlapSkin: Int32 = 0

    /// The handle of the neutral waving flag's skin, which baseq3 never loads (`neutralFlagFlapSkin`).
    var neutralFlagFlapSkin: Int32 = 0
}
