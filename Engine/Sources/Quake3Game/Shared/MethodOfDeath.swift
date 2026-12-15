// SPDX-License-Identifier: GPL-2.0-or-later

/// What killed or hurt a player, as the obituary event and the log give it (`meansOfDeath_t`, `bg_public.h`).
///
/// The raw value is the number the game puts in an obituary's event parameter and in the log's `Kill:` line; a
/// client draws its own message from it. These are the base game's: *Team Arena*'s weapons come before the
/// grappling hook there, which moves its number.
///
/// ```swift
/// try game.damage(target, inflictor: nil, attacker: nil, amount: 10, method: .falling)
/// ```
public enum MethodOfDeath: Int32, CaseIterable, Sendable {
    /// Nothing known.
    case unknown

    /// The shotgun.
    case shotgun

    /// The gauntlet.
    case gauntlet

    /// The machine gun.
    case machineGun

    /// A grenade that hit.
    case grenade

    /// A grenade's explosion.
    case grenadeSplash

    /// A rocket that hit.
    case rocket

    /// A rocket's explosion.
    case rocketSplash

    /// A plasma bolt that hit.
    case plasma

    /// A plasma bolt's splash.
    case plasmaSplash

    /// The railgun.
    case railgun

    /// The lightning gun.
    case lightning

    /// A BFG ball that hit.
    case bfg

    /// A BFG ball's explosion.
    case bfgSplash

    /// Drowning.
    case water

    /// Slime.
    case slime

    /// Lava.
    case lava

    /// Crushed by a mover.
    case crush

    /// Another player teleporting into the same place.
    case telefrag

    /// A fall.
    case falling

    /// The `kill` command, or a team change.
    case suicide

    /// A `target_laser`.
    case targetLaser

    /// A `trigger_hurt`.
    case triggerHurt

    /// The grappling hook.
    case grapple

    /// The name the log gives the method, as id spells it (`modNames`, `g_combat.c`).
    public var logName: String {
        switch self {
        case .unknown: "MOD_UNKNOWN"
        case .shotgun: "MOD_SHOTGUN"
        case .gauntlet: "MOD_GAUNTLET"
        case .machineGun: "MOD_MACHINEGUN"
        case .grenade: "MOD_GRENADE"
        case .grenadeSplash: "MOD_GRENADE_SPLASH"
        case .rocket: "MOD_ROCKET"
        case .rocketSplash: "MOD_ROCKET_SPLASH"
        case .plasma: "MOD_PLASMA"
        case .plasmaSplash: "MOD_PLASMA_SPLASH"
        case .railgun: "MOD_RAILGUN"
        case .lightning: "MOD_LIGHTNING"
        case .bfg: "MOD_BFG"
        case .bfgSplash: "MOD_BFG_SPLASH"
        case .water: "MOD_WATER"
        case .slime: "MOD_SLIME"
        case .lava: "MOD_LAVA"
        case .crush: "MOD_CRUSH"
        case .telefrag: "MOD_TELEFRAG"
        case .falling: "MOD_FALLING"
        case .suicide: "MOD_SUICIDE"
        case .targetLaser: "MOD_TARGET_LASER"
        case .triggerHurt: "MOD_TRIGGER_HURT"
        case .grapple: "MOD_GRAPPLE"
        }
    }
}
