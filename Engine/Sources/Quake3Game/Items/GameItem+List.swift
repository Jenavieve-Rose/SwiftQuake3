// SPDX-License-Identifier: GPL-2.0-or-later

extension GameItem {
    /// Every item of the base game, in id's order, after an empty first entry (`bg_itemlist`, `bg_misc.c`).
    ///
    /// The order is part of the protocol: entities and statistics name items by their place here.
    public static let all: [GameItem] = [
        GameItem(nil, nil, [], nil, nil, 0, .bad, 0),
        GameItem(
            "item_armor_shard", "sound/misc/ar1_pkup.wav",
            ["models/powerups/armor/shard.md3", "models/powerups/armor/shard_sphere.md3"], "icons/iconr_shard",
            "Armor Shard", 5, .armour, 0
        ),
        GameItem(
            "item_armor_combat", "sound/misc/ar2_pkup.wav", ["models/powerups/armor/armor_yel.md3"],
            "icons/iconr_yellow", "Armor", 50, .armour, 0
        ),
        GameItem(
            "item_armor_body", "sound/misc/ar2_pkup.wav", ["models/powerups/armor/armor_red.md3"], "icons/iconr_red",
            "Heavy Armor", 100, .armour, 0
        ),
        GameItem(
            "item_health_small", "sound/items/s_health.wav",
            ["models/powerups/health/small_cross.md3", "models/powerups/health/small_sphere.md3"],
            "icons/iconh_green", "5 Health", 5, .health, 0
        ),
        GameItem(
            "item_health", "sound/items/n_health.wav",
            ["models/powerups/health/medium_cross.md3", "models/powerups/health/medium_sphere.md3"],
            "icons/iconh_yellow", "25 Health", 25, .health, 0
        ),
        GameItem(
            "item_health_large", "sound/items/l_health.wav",
            ["models/powerups/health/large_cross.md3", "models/powerups/health/large_sphere.md3"], "icons/iconh_red",
            "50 Health", 50, .health, 0
        ),
        GameItem(
            "item_health_mega", "sound/items/m_health.wav",
            ["models/powerups/health/mega_cross.md3", "models/powerups/health/mega_sphere.md3"], "icons/iconh_mega",
            "Mega Health", 100, .health, 0
        ),
        GameItem(
            "weapon_gauntlet", "sound/misc/w_pkup.wav", ["models/weapons2/gauntlet/gauntlet.md3"],
            "icons/iconw_gauntlet", "Gauntlet", 0, .weapon, Weapon.gauntlet.rawValue
        ),
        GameItem(
            "weapon_shotgun", "sound/misc/w_pkup.wav", ["models/weapons2/shotgun/shotgun.md3"],
            "icons/iconw_shotgun", "Shotgun", 10, .weapon, Weapon.shotgun.rawValue
        ),
        GameItem(
            "weapon_machinegun", "sound/misc/w_pkup.wav", ["models/weapons2/machinegun/machinegun.md3"],
            "icons/iconw_machinegun", "Machinegun", 40, .weapon, Weapon.machineGun.rawValue
        ),
        GameItem(
            "weapon_grenadelauncher", "sound/misc/w_pkup.wav", ["models/weapons2/grenadel/grenadel.md3"],
            "icons/iconw_grenade", "Grenade Launcher", 10, .weapon, Weapon.grenadeLauncher.rawValue,
            sounds: "sound/weapons/grenade/hgrenb1a.wav sound/weapons/grenade/hgrenb2a.wav"
        ),
        GameItem(
            "weapon_rocketlauncher", "sound/misc/w_pkup.wav", ["models/weapons2/rocketl/rocketl.md3"],
            "icons/iconw_rocket", "Rocket Launcher", 10, .weapon, Weapon.rocketLauncher.rawValue
        ),
        GameItem(
            "weapon_lightning", "sound/misc/w_pkup.wav", ["models/weapons2/lightning/lightning.md3"],
            "icons/iconw_lightning", "Lightning Gun", 100, .weapon, Weapon.lightningGun.rawValue
        ),
        GameItem(
            "weapon_railgun", "sound/misc/w_pkup.wav", ["models/weapons2/railgun/railgun.md3"],
            "icons/iconw_railgun", "Railgun", 10, .weapon, Weapon.railgun.rawValue
        ),
        GameItem(
            "weapon_plasmagun", "sound/misc/w_pkup.wav", ["models/weapons2/plasma/plasma.md3"], "icons/iconw_plasma",
            "Plasma Gun", 50, .weapon, Weapon.plasmaGun.rawValue
        ),
        GameItem(
            "weapon_bfg", "sound/misc/w_pkup.wav", ["models/weapons2/bfg/bfg.md3"], "icons/iconw_bfg", "BFG10K", 20,
            .weapon, Weapon.bfg.rawValue
        ),
        GameItem(
            "weapon_grapplinghook", "sound/misc/w_pkup.wav", ["models/weapons2/grapple/grapple.md3"],
            "icons/iconw_grapple", "Grappling Hook", 0, .weapon, Weapon.grapplingHook.rawValue
        ),
        GameItem(
            "ammo_shells", "sound/misc/am_pkup.wav", ["models/powerups/ammo/shotgunam.md3"], "icons/icona_shotgun",
            "Shells", 10, .ammunition, Weapon.shotgun.rawValue
        ),
        GameItem(
            "ammo_bullets", "sound/misc/am_pkup.wav", ["models/powerups/ammo/machinegunam.md3"],
            "icons/icona_machinegun", "Bullets", 50, .ammunition, Weapon.machineGun.rawValue
        ),
        GameItem(
            "ammo_grenades", "sound/misc/am_pkup.wav", ["models/powerups/ammo/grenadeam.md3"], "icons/icona_grenade",
            "Grenades", 5, .ammunition, Weapon.grenadeLauncher.rawValue
        ),
        GameItem(
            "ammo_cells", "sound/misc/am_pkup.wav", ["models/powerups/ammo/plasmaam.md3"], "icons/icona_plasma",
            "Cells", 30, .ammunition, Weapon.plasmaGun.rawValue
        ),
        GameItem(
            "ammo_lightning", "sound/misc/am_pkup.wav", ["models/powerups/ammo/lightningam.md3"],
            "icons/icona_lightning", "Lightning", 60, .ammunition, Weapon.lightningGun.rawValue
        ),
        GameItem(
            "ammo_rockets", "sound/misc/am_pkup.wav", ["models/powerups/ammo/rocketam.md3"], "icons/icona_rocket",
            "Rockets", 5, .ammunition, Weapon.rocketLauncher.rawValue
        ),
        GameItem(
            "ammo_slugs", "sound/misc/am_pkup.wav", ["models/powerups/ammo/railgunam.md3"], "icons/icona_railgun",
            "Slugs", 10, .ammunition, Weapon.railgun.rawValue
        ),
        GameItem(
            "ammo_bfg", "sound/misc/am_pkup.wav", ["models/powerups/ammo/bfgam.md3"], "icons/icona_bfg", "Bfg Ammo",
            15, .ammunition, Weapon.bfg.rawValue
        ),
        GameItem(
            "holdable_teleporter", "sound/items/holdable.wav", ["models/powerups/holdable/teleporter.md3"],
            "icons/teleporter", "Personal Teleporter", 60, .holdable, HoldableItem.teleporter.rawValue
        ),
        GameItem(
            "holdable_medkit", "sound/items/holdable.wav",
            ["models/powerups/holdable/medkit.md3", "models/powerups/holdable/medkit_sphere.md3"], "icons/medkit",
            "Medkit", 60, .holdable, HoldableItem.medkit.rawValue, sounds: "sound/items/use_medkit.wav"
        ),
        GameItem(
            "item_quad", "sound/items/quaddamage.wav",
            ["models/powerups/instant/quad.md3", "models/powerups/instant/quad_ring.md3"], "icons/quad",
            "Quad Damage", 30, .powerup, Int32(Powerup.quad.rawValue),
            sounds: "sound/items/damage2.wav sound/items/damage3.wav"
        ),
        GameItem(
            "item_enviro", "sound/items/protect.wav",
            ["models/powerups/instant/enviro.md3", "models/powerups/instant/enviro_ring.md3"], "icons/envirosuit",
            "Battle Suit", 30, .powerup, Int32(Powerup.battleSuit.rawValue),
            sounds: "sound/items/airout.wav sound/items/protect3.wav"
        ),
        GameItem(
            "item_haste", "sound/items/haste.wav",
            ["models/powerups/instant/haste.md3", "models/powerups/instant/haste_ring.md3"], "icons/haste", "Speed",
            30, .powerup, Int32(Powerup.haste.rawValue)
        ),
        GameItem(
            "item_invis", "sound/items/invisibility.wav",
            ["models/powerups/instant/invis.md3", "models/powerups/instant/invis_ring.md3"], "icons/invis",
            "Invisibility", 30, .powerup, Int32(Powerup.invisibility.rawValue)
        ),
        GameItem(
            "item_regen", "sound/items/regeneration.wav",
            ["models/powerups/instant/regen.md3", "models/powerups/instant/regen_ring.md3"], "icons/regen",
            "Regeneration", 30, .powerup, Int32(Powerup.regeneration.rawValue), sounds: "sound/items/regen.wav"
        ),
        GameItem(
            "item_flight", "sound/items/flight.wav",
            ["models/powerups/instant/flight.md3", "models/powerups/instant/flight_ring.md3"], "icons/flight",
            "Flight", 60, .powerup, Int32(Powerup.flight.rawValue), sounds: "sound/items/flight.wav"
        ),
        GameItem(
            "team_CTF_redflag", nil, ["models/flags/r_flag.md3"], "icons/iconf_red1", "Red Flag", 0, .team,
            Int32(Powerup.redFlag.rawValue)
        ),
        GameItem(
            "team_CTF_blueflag", nil, ["models/flags/b_flag.md3"], "icons/iconf_blu1", "Blue Flag", 0, .team,
            Int32(Powerup.blueFlag.rawValue)
        ),
    ]
}
