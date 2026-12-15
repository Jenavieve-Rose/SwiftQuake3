// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeClientGame {
    /// Loads the world, the module's pictures and models, the items present, the marks, the map's models and
    /// the models the server named (`CG_RegisterGraphics`, `cg_main.c`).
    ///
    /// Capture-the-flag and team media load only in those games. The loading screen is drawn after the map's
    /// name and again before the media.
    ///
    /// - Throws: `EngineError.drop(_:)` when the world is malformed, or an item's files are.
    mutating func registerGraphics() throws(EngineError) {
        view.renderView = RenderView()
        services.clearScene()
        try showLoading(level.mapName)
        try services.loadWorld(level.mapName)
        try showLoading("game media")

        for (index, name) in Self.statusBarDigits.enumerated() {
            level.media.shaders.numbers[index] = shader(name)
        }
        for skill in 0..<5 {
            level.media.shaders.botSkills[skill] = shader("menu/art/skill\(skill + 1).tga")
        }
        try register([
            .shader(\.viewBloodShader, "viewBloodBlend"),
            .shader(\.deferShader, "gfx/2d/defer.tga", hasMipmaps: false),
            .shader(\.scoreboardName, "menu/tab/name.tga", hasMipmaps: false),
            .shader(\.scoreboardPing, "menu/tab/ping.tga", hasMipmaps: false),
            .shader(\.scoreboardScore, "menu/tab/score.tga", hasMipmaps: false),
            .shader(\.scoreboardTime, "menu/tab/time.tga", hasMipmaps: false),
            .shader(\.smokePuffShader, "smokePuff"),
            .shader(\.smokePuffRageProShader, "smokePuffRagePro"),
            .shader(\.shotgunSmokePuffShader, "shotgunSmokePuff"),
            .shader(\.plasmaBallShader, "sprites/plasma1"),
            .shader(\.bloodTrailShader, "bloodTrail"),
            .shader(\.lagometerShader, "lagometer"),
            .shader(\.connectionShader, "disconnected"),
            .shader(\.waterBubbleShader, "waterBubble"),
            .shader(\.tracerShader, "gfx/misc/tracer"),
            .shader(\.selectShader, "gfx/2d/select"),
        ])
        for crosshair in 0..<Self.crosshairCount {
            let letter = String(UnicodeScalar(UInt8(ascii: "a") + UInt8(crosshair)))
            level.media.shaders.crosshairs[crosshair] = shader("gfx/2d/crosshair" + letter)
        }
        try register([
            .shader(\.backTileShader, "gfx/2d/backtile"),
            .shader(\.noAmmunitionShader, "icons/noammo"),
            .shader(\.quadShader, "powerups/quad"),
            .shader(\.quadWeaponShader, "powerups/quadWeapon"),
            .shader(\.battleSuitShader, "powerups/battleSuit"),
            .shader(\.battleWeaponShader, "powerups/battleWeapon"),
            .shader(\.invisibilityShader, "powerups/invisibility"),
            .shader(\.regenShader, "powerups/regen"),
            .shader(\.hastePuffShader, "hasteSmokePuff"),
        ])
        let isCaptureTheFlag = level.gameType == GameType.captureTheFlag.rawValue
        if isCaptureTheFlag || isBuildingScript {
            try register([
                .model(\.redCubeModel, "models/powerups/orb/r_orb.md3"),
                .model(\.blueCubeModel, "models/powerups/orb/b_orb.md3"),
                .shader(\.redCubeIcon, "icons/skull_red"),
                .shader(\.blueCubeIcon, "icons/skull_blue"),
            ])
        }
        if isCaptureTheFlag || isBuildingScript {
            try register([
                .model(\.redFlagModel, "models/flags/r_flag.md3"),
                .model(\.blueFlagModel, "models/flags/b_flag.md3"),
            ])
            for status in 0..<3 {
                level.media.shaders.redFlags[status] = shader("icons/iconf_red\(status + 1)", hasMipmaps: false)
            }
            for status in 0..<3 {
                level.media.shaders.blueFlags[status] = shader("icons/iconf_blu\(status + 1)", hasMipmaps: false)
            }
        }
        if level.gameType >= GameType.team.rawValue || isBuildingScript {
            try register([
                .shader(\.friendShader, "sprites/foe"),
                .shader(\.redQuadShader, "powerups/blueflag"),
                .shader(\.teamStatusBar, "gfx/2d/colorbar.tga"),
            ])
        }
        try register([
            .model(\.armourModel, "models/powerups/armor/armor_yel.md3"),
            .shader(\.armourIcon, "icons/iconr_yellow", hasMipmaps: false),
            .model(\.machinegunBrassModel, "models/weapons2/shells/m_shell.md3"),
            .model(\.shotgunBrassModel, "models/weapons2/shells/s_shell.md3"),
            .model(\.gibAbdomen, "models/gibs/abdomen.md3"),
            .model(\.gibArm, "models/gibs/arm.md3"),
            .model(\.gibChest, "models/gibs/chest.md3"),
            .model(\.gibFist, "models/gibs/fist.md3"),
            .model(\.gibFoot, "models/gibs/foot.md3"),
            .model(\.gibForearm, "models/gibs/forearm.md3"),
            .model(\.gibIntestine, "models/gibs/intestine.md3"),
            .model(\.gibLeg, "models/gibs/leg.md3"),
            .model(\.gibSkull, "models/gibs/skull.md3"),
            .model(\.gibBrain, "models/gibs/brain.md3"),
            .model(\.smokeShellModel, "models/weapons2/shells/s_shell.md3"),
            .shader(\.balloonShader, "sprites/balloon3"),
            .shader(\.bloodExplosionShader, "bloodExplosion"),
            .model(\.bulletFlashModel, "models/weaphits/bullet.md3"),
            .model(\.ringFlashModel, "models/weaphits/ring02.md3"),
            .model(\.dishFlashModel, "models/weaphits/boom01.md3"),
            .model(\.teleportEffectModel, "models/misc/telep.md3"),
            .shader(\.teleportEffectShader, "teleportEffect"),
            .model(\.invulnerabilityPowerupModel, "models/powerups/shield/shield.md3"),
            .shader(\.medalImpressive, "medal_impressive", hasMipmaps: false),
            .shader(\.medalExcellent, "medal_excellent", hasMipmaps: false),
            .shader(\.medalGauntlet, "medal_gauntlet", hasMipmaps: false),
            .shader(\.medalDefend, "medal_defend", hasMipmaps: false),
            .shader(\.medalAssist, "medal_assist", hasMipmaps: false),
            .shader(\.medalCapture, "medal_capture", hasMipmaps: false),
        ])

        items = [ItemInformation](repeating: ItemInformation(), count: Self.itemCount)
        weapons = [WeaponInformation](repeating: WeaponInformation(), count: Self.weaponCount)
        let present = configurationString(GameConfigurationStrings.items).gameBytes
        for item in 1..<GameItem.all.count
        where (item < present.count && present[item] == UInt8(ascii: "1")) || isBuildingScript {
            try showLoadingItem(item)
            try registerItemVisuals(item)
        }

        try register([
            .shader(\.bulletMarkShader, "gfx/damage/bullet_mrk"),
            .shader(\.burnMarkShader, "gfx/damage/burn_med_mrk"),
            .shader(\.holeMarkShader, "gfx/damage/hole_lg_mrk"),
            .shader(\.energyMarkShader, "gfx/damage/plasma_mrk"),
            .shader(\.shadowMarkShader, "markShadow"),
            .shader(\.wakeMarkShader, "wake"),
            .shader(\.bloodMarkShader, "bloodMark"),
        ])

        level.inlineModelCount = services.inlineModelCount()
        for index in 1..<max(1, Int(level.inlineModelCount)) {
            let handle = model("*\(index)")
            level.inlineDrawModels[index] = handle
            let bounds = services.modelBounds(handle)
            level.inlineModelMidpoints[index] = bounds.minimum + 0.5 * (bounds.maximum - bounds.minimum)
        }
        for index in 1..<GameConfigurationStrings.modelCount {
            let name = configurationString(GameConfigurationStrings.models + index)
            if name.isEmpty { break }
            level.gameModels[index] = model(name)
        }
        clearParticles()
    }

    /// The status bar's digits, 0 to 9 and then the minus sign (`sb_nums`, `cg_main.c`).
    static let statusBarDigits = [
        "gfx/2d/numbers/zero_32b", "gfx/2d/numbers/one_32b", "gfx/2d/numbers/two_32b", "gfx/2d/numbers/three_32b",
        "gfx/2d/numbers/four_32b", "gfx/2d/numbers/five_32b", "gfx/2d/numbers/six_32b", "gfx/2d/numbers/seven_32b",
        "gfx/2d/numbers/eight_32b", "gfx/2d/numbers/nine_32b", "gfx/2d/numbers/minus_32b",
    ]

    /// The number of crosshairs (`NUM_CROSSHAIRS`, `cg_local.h`).
    static let crosshairCount = 10
}
