// SPDX-License-Identifier: GPL-2.0-or-later

/// A spawn function of the native module, named by the class it spawns (`spawns`, `g_spawn.c`).
///
/// The cases keep the order of id's table, without Team Arena's. ``NativeGame`` runs the ones it has ported and
/// stops the level with a note for the rest; a class that isn't here and isn't an item has no spawn function.
/// `func_group` spawns as `info_null` does.
///
/// ```swift
/// let function = SpawnFunction(rawValue: "info_null")  // .infoNull
/// ```
enum SpawnFunction: String, CaseIterable, Sendable {
    /// Spawns a `info_player_start`.
    case infoPlayerStart = "info_player_start"

    /// Spawns a `info_player_deathmatch`.
    case infoPlayerDeathmatch = "info_player_deathmatch"

    /// Spawns a `info_player_intermission`.
    case infoPlayerIntermission = "info_player_intermission"

    /// Spawns a `info_null`.
    case infoNull = "info_null"

    /// Spawns a `info_notnull`.
    case infoNotNull = "info_notnull"

    /// Spawns a `info_camp`.
    case infoCamp = "info_camp"

    /// Spawns a `func_plat`.
    case funcPlat = "func_plat"

    /// Spawns a `func_button`.
    case funcButton = "func_button"

    /// Spawns a `func_door`.
    case funcDoor = "func_door"

    /// Spawns a `func_static`.
    case funcStatic = "func_static"

    /// Spawns a `func_rotating`.
    case funcRotating = "func_rotating"

    /// Spawns a `func_bobbing`.
    case funcBobbing = "func_bobbing"

    /// Spawns a `func_pendulum`.
    case funcPendulum = "func_pendulum"

    /// Spawns a `func_train`.
    case funcTrain = "func_train"

    /// Spawns a `func_group`.
    case funcGroup = "func_group"

    /// Spawns a `func_timer`.
    case funcTimer = "func_timer"

    /// Spawns a `trigger_always`.
    case triggerAlways = "trigger_always"

    /// Spawns a `trigger_multiple`.
    case triggerMultiple = "trigger_multiple"

    /// Spawns a `trigger_push`.
    case triggerPush = "trigger_push"

    /// Spawns a `trigger_teleport`.
    case triggerTeleport = "trigger_teleport"

    /// Spawns a `trigger_hurt`.
    case triggerHurt = "trigger_hurt"

    /// Spawns a `target_give`.
    case targetGive = "target_give"

    /// Spawns a `target_remove_powerups`.
    case targetRemovePowerups = "target_remove_powerups"

    /// Spawns a `target_delay`.
    case targetDelay = "target_delay"

    /// Spawns a `target_speaker`.
    case targetSpeaker = "target_speaker"

    /// Spawns a `target_print`.
    case targetPrint = "target_print"

    /// Spawns a `target_laser`.
    case targetLaser = "target_laser"

    /// Spawns a `target_score`.
    case targetScore = "target_score"

    /// Spawns a `target_teleporter`.
    case targetTeleporter = "target_teleporter"

    /// Spawns a `target_relay`.
    case targetRelay = "target_relay"

    /// Spawns a `target_kill`.
    case targetKill = "target_kill"

    /// Spawns a `target_position`.
    case targetPosition = "target_position"

    /// Spawns a `target_location`.
    case targetLocation = "target_location"

    /// Spawns a `target_push`.
    case targetPush = "target_push"

    /// Spawns a `light`.
    case light = "light"

    /// Spawns a `path_corner`.
    case pathCorner = "path_corner"

    /// Spawns a `misc_teleporter_dest`.
    case miscTeleporterDestination = "misc_teleporter_dest"

    /// Spawns a `misc_model`.
    case miscModel = "misc_model"

    /// Spawns a `misc_portal_surface`.
    case miscPortalSurface = "misc_portal_surface"

    /// Spawns a `misc_portal_camera`.
    case miscPortalCamera = "misc_portal_camera"

    /// Spawns a `shooter_rocket`.
    case shooterRocket = "shooter_rocket"

    /// Spawns a `shooter_grenade`.
    case shooterGrenade = "shooter_grenade"

    /// Spawns a `shooter_plasma`.
    case shooterPlasma = "shooter_plasma"

    /// Spawns a `team_CTF_redplayer`.
    case teamRedPlayer = "team_CTF_redplayer"

    /// Spawns a `team_CTF_blueplayer`.
    case teamBluePlayer = "team_CTF_blueplayer"

    /// Spawns a `team_CTF_redspawn`.
    case teamRedSpawn = "team_CTF_redspawn"

    /// Spawns a `team_CTF_bluespawn`.
    case teamBlueSpawn = "team_CTF_bluespawn"

    /// Spawns a `item_botroam`.
    case itemBotRoam = "item_botroam"
}

extension Array where Element == UInt8 {
    /// Returns `true` if the bytes contain `other` as a run of bytes (`strstr`); otherwise, `false`.
    ///
    /// - Parameter other: The bytes to look for; empty is always found.
    /// - Returns: Whether they are there.
    func contains(subsequence other: [UInt8]) -> Bool {
        guard !other.isEmpty else { return true }
        guard count >= other.count else { return false }
        return (0...(count - other.count)).contains { self[$0..<($0 + other.count)].elementsEqual(other) }
    }
}
