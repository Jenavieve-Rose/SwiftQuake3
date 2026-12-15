// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeClientGame {
    /// A Boolean value that indicates whether `cg_buildScript` is set, which loads everything so that a build
    /// script can list it.
    var isBuildingScript: Bool { variable(.buildScript).integer != 0 }

    /// Loads the sounds the module plays itself, the items' sounds and the sounds the server named
    /// (`CG_RegisterSounds`, `cg_main.c`).
    ///
    /// Team and capture-the-flag announcements load only in those games. The order of the loads is id's.
    ///
    /// - Throws: `EngineError.drop(_:)` when an item's sound list is malformed, or a sound's name is too long.
    mutating func registerSounds() throws(EngineError) {
        try register([
            .sound(\.oneMinuteSound, "sound/feedback/1_minute.wav", isCompressed: true),
            .sound(\.fiveMinuteSound, "sound/feedback/5_minute.wav", isCompressed: true),
            .sound(\.suddenDeathSound, "sound/feedback/sudden_death.wav", isCompressed: true),
            .sound(\.oneFragSound, "sound/feedback/1_frag.wav", isCompressed: true),
            .sound(\.twoFragSound, "sound/feedback/2_frags.wav", isCompressed: true),
            .sound(\.threeFragSound, "sound/feedback/3_frags.wav", isCompressed: true),
            .sound(\.count3Sound, "sound/feedback/three.wav", isCompressed: true),
            .sound(\.count2Sound, "sound/feedback/two.wav", isCompressed: true),
            .sound(\.count1Sound, "sound/feedback/one.wav", isCompressed: true),
            .sound(\.countFightSound, "sound/feedback/fight.wav", isCompressed: true),
            .sound(\.countPrepareSound, "sound/feedback/prepare.wav", isCompressed: true),
        ])
        if level.gameType >= GameType.team.rawValue || isBuildingScript {
            try register([
                .sound(\.captureAwardSound, "sound/teamplay/flagcapture_yourteam.wav", isCompressed: true),
                .sound(\.redLeadsSound, "sound/feedback/redleads.wav", isCompressed: true),
                .sound(\.blueLeadsSound, "sound/feedback/blueleads.wav", isCompressed: true),
                .sound(\.teamsTiedSound, "sound/feedback/teamstied.wav", isCompressed: true),
                .sound(\.hitTeamSound, "sound/feedback/hit_teammate.wav", isCompressed: true),
                .sound(\.redScoredSound, "sound/teamplay/voc_red_scores.wav", isCompressed: true),
                .sound(\.blueScoredSound, "sound/teamplay/voc_blue_scores.wav", isCompressed: true),
                .sound(\.captureYourTeamSound, "sound/teamplay/flagcapture_yourteam.wav", isCompressed: true),
                .sound(\.captureOpponentSound, "sound/teamplay/flagcapture_opponent.wav", isCompressed: true),
                .sound(\.returnYourTeamSound, "sound/teamplay/flagreturn_yourteam.wav", isCompressed: true),
                .sound(\.returnOpponentSound, "sound/teamplay/flagreturn_opponent.wav", isCompressed: true),
                .sound(\.takenYourTeamSound, "sound/teamplay/flagtaken_yourteam.wav", isCompressed: true),
                .sound(\.takenOpponentSound, "sound/teamplay/flagtaken_opponent.wav", isCompressed: true),
            ])
            if level.gameType == GameType.captureTheFlag.rawValue || isBuildingScript {
                try register([
                    .sound(\.redFlagReturnedSound, "sound/teamplay/voc_red_returned.wav", isCompressed: true),
                    .sound(\.blueFlagReturnedSound, "sound/teamplay/voc_blue_returned.wav", isCompressed: true),
                    .sound(\.enemyTookYourFlagSound, "sound/teamplay/voc_enemy_flag.wav", isCompressed: true),
                    .sound(\.yourTeamTookEnemyFlagSound, "sound/teamplay/voc_team_flag.wav", isCompressed: true),
                ])
            }
            try register([
                .sound(\.youHaveFlagSound, "sound/teamplay/voc_you_flag.wav", isCompressed: true),
                .sound(\.holyShitSound, "sound/feedback/voc_holyshit.wav", isCompressed: true),
                .sound(\.neutralFlagReturnedSound, "sound/teamplay/flagreturn_opponent.wav", isCompressed: true),
                .sound(\.yourTeamTookTheFlagSound, "sound/teamplay/voc_team_1flag.wav", isCompressed: true),
                .sound(\.enemyTookTheFlagSound, "sound/teamplay/voc_enemy_1flag.wav", isCompressed: true),
            ])
        }
        try register([
            .sound(\.tracerSound, "sound/weapons/machinegun/buletby1.wav"),
            .sound(\.selectSound, "sound/weapons/change.wav"),
            .sound(\.wearOffSound, "sound/items/wearoff.wav"),
            .sound(\.useNothingSound, "sound/items/use_nothing.wav"),
            .sound(\.gibSound, "sound/player/gibsplt1.wav"),
            .sound(\.gibBounce1Sound, "sound/player/gibimp1.wav"),
            .sound(\.gibBounce2Sound, "sound/player/gibimp2.wav"),
            .sound(\.gibBounce3Sound, "sound/player/gibimp3.wav"),
            .sound(\.teleInSound, "sound/world/telein.wav"),
            .sound(\.teleOutSound, "sound/world/teleout.wav"),
            .sound(\.respawnSound, "sound/items/respawn1.wav"),
            .sound(\.noAmmoSound, "sound/weapons/noammo.wav"),
            .sound(\.talkSound, "sound/player/talk.wav"),
            .sound(\.landSound, "sound/player/land1.wav"),
            .sound(\.hitSound, "sound/feedback/hit.wav"),
            .sound(\.impressiveSound, "sound/feedback/impressive.wav", isCompressed: true),
            .sound(\.excellentSound, "sound/feedback/excellent.wav", isCompressed: true),
            .sound(\.deniedSound, "sound/feedback/denied.wav", isCompressed: true),
            .sound(\.humiliationSound, "sound/feedback/humiliation.wav", isCompressed: true),
            .sound(\.assistSound, "sound/feedback/assist.wav", isCompressed: true),
            .sound(\.defendSound, "sound/feedback/defense.wav", isCompressed: true),
            .sound(\.takenLeadSound, "sound/feedback/takenlead.wav", isCompressed: true),
            .sound(\.tiedLeadSound, "sound/feedback/tiedlead.wav", isCompressed: true),
            .sound(\.lostLeadSound, "sound/feedback/lostlead.wav", isCompressed: true),
            .sound(\.waterInSound, "sound/player/watr_in.wav"),
            .sound(\.waterOutSound, "sound/player/watr_out.wav"),
            .sound(\.waterUnderSound, "sound/player/watr_un.wav"),
            .sound(\.jumpPadSound, "sound/world/jumppad.wav"),
        ])
        let footsteps: [(Footstep, String)] = [
            (.normal, "step"), (.boot, "boot"), (.flesh, "flesh"), (.mechanical, "mech"), (.energy, "energy"),
            (.splash, "splash"), (.metal, "clank"),
        ]
        for step in 0..<4 {
            for (kind, name) in footsteps {
                level.media.sounds.footsteps[kind.rawValue][step] = try sound(
                    "sound/player/footsteps/\(name)\(step + 1).wav")
            }
        }
        for item in 1..<GameItem.all.count {
            try registerItemSounds(GameItem.all[item])
        }
        for index in 1..<GameConfigurationStrings.soundCount {
            let name = configurationString(GameConfigurationStrings.sounds + index)
            guard let first = name.gameBytes.first else { break }
            if first == UInt8(ascii: "*") { continue }
            level.gameSounds[index] = try sound(name)
        }
        try register([
            .sound(\.flightSound, "sound/items/flight.wav"),
            .sound(\.medkitSound, "sound/items/use_medkit.wav"),
            .sound(\.quadSound, "sound/items/damage3.wav"),
            .sound(\.ricochet1Sound, "sound/weapons/machinegun/ric1.wav"),
            .sound(\.ricochet2Sound, "sound/weapons/machinegun/ric2.wav"),
            .sound(\.ricochet3Sound, "sound/weapons/machinegun/ric3.wav"),
            .sound(\.railgunFireSound, "sound/weapons/railgun/railgf1a.wav"),
            .sound(\.rocketExplosionSound, "sound/weapons/rocket/rocklx1a.wav"),
            .sound(\.plasmaExplosionSound, "sound/weapons/plasma/plasmx1a.wav"),
            .sound(\.regenSound, "sound/items/regen.wav"),
            .sound(\.protectSound, "sound/items/protect3.wav"),
            .sound(\.megaHealthSound, "sound/items/n_health.wav"),
            .sound(\.grenadeBounce1Sound, "sound/weapons/grenade/hgrenb1a.wav"),
            .sound(\.grenadeBounce2Sound, "sound/weapons/grenade/hgrenb2a.wav"),
        ])
    }

    /// Loads an item's pickup sound and the `.wav` files of its sound list (`CG_RegisterItemSounds`,
    /// `cg_main.c`).
    ///
    /// - Parameter item: The item.
    /// - Throws: `EngineError.drop(_:)` when a name in the list is under 5 or over 63 bytes long.
    func registerItemSounds(_ item: GameItem) throws(EngineError) {
        if let pickup = item.pickupSound {
            _ = try sound(pickup)
        }
        let list = item.sounds.gameBytes
        var cursor = 0
        while cursor < list.count {
            let start = cursor
            while cursor < list.count, list[cursor] != UInt8(ascii: " ") {
                cursor += 1
            }
            let name = list[start..<cursor]
            guard name.count < Self.pathCapacity, name.count >= 5 else {
                throw error("PrecacheItem: %s has bad precache string", .string(item.className))
            }
            if cursor < list.count {
                cursor += 1
            }
            if name.suffix(3).elementsEqual("wav".utf8) {
                _ = try sound(String(gameBytes: name))
            }
        }
    }

    /// Loads a sound (`trap_S_RegisterSound`).
    ///
    /// - Parameters:
    ///   - name: The sound's path.
    ///   - isCompressed: Whether the sound may be kept compressed.
    /// - Returns: The sound's handle, or 0 when it is missing.
    /// - Throws: `EngineError.drop(_:)` when `name` is too long.
    func sound(_ name: String, isCompressed: Bool = false) throws(EngineError) -> Int32 {
        try services.registerSound(name, isCompressed: isCompressed)
    }

    /// Loads a shader (`trap_R_RegisterShader`, or `trap_R_RegisterShaderNoMip` without mipmaps).
    ///
    /// - Parameters:
    ///   - name: The shader's name, or an image's path.
    ///   - hasMipmaps: Whether the image has mipmaps; 2D pictures have none.
    /// - Returns: The shader's handle; the default shader's when it is missing.
    func shader(_ name: String, hasMipmaps: Bool = true) -> Int32 {
        services.registerShader(name, hasMipmaps: hasMipmaps)
    }

    /// Loads a model (`trap_R_RegisterModel`).
    ///
    /// - Parameter name: The model's path, or `*` and an inline model's number.
    /// - Returns: The model's handle, or 0 when it is missing.
    func model(_ name: String) -> Int32 { services.registerModel(name) }
}
