// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/inv.h (`INVENTORY_*`, `ENEMY_HORIZONTAL_DIST`, `ENEMY_HEIGHT`, `MODELINDEX_TELEPORTER`,
// `MODELINDEX_MEDKIT`)

/// A slot of a bot's inventory, the array the item and weapon weights read.
///
/// The bot AI keeps an inventory of ``BotState/inventoryCount`` numbers for each bot, refreshed from the bot's player
/// state every frame (`BotUpdateInventory`), and the library's fuzzy weights look slots up by these numbers. Weapons,
/// holdable items and powerups hold 1 or 0; ammunition, armour and health hold counts; ``enemyHorizontalDistance``
/// and ``enemyHeight`` describe the bot's current enemy. Slots that only Team Arena fills (the nail gun, the scout
/// and so on) stay 0 in Quake III Arena but are still read.
///
/// ```swift
/// let health = bots.states[client].inventory[BotInventory.health]
/// ```
enum BotInventory {
    /// The armour points.
    static let armour = 1

    /// Whether the bot has the gauntlet.
    static let gauntlet = 4

    /// Whether the bot has the shotgun.
    static let shotgun = 5

    /// Whether the bot has the machine gun.
    static let machineGun = 6

    /// Whether the bot has the grenade launcher.
    static let grenadeLauncher = 7

    /// Whether the bot has the rocket launcher.
    static let rocketLauncher = 8

    /// Whether the bot has the lightning gun.
    static let lightningGun = 9

    /// Whether the bot has the railgun.
    static let railgun = 10

    /// Whether the bot has the plasma gun.
    static let plasmaGun = 11

    /// Whether the bot has the BFG10K.
    static let bfg = 13

    /// Whether the bot has the grappling hook.
    static let grapplingHook = 14

    /// Whether the bot has the nail gun (Team Arena).
    static let nailGun = 15

    /// Whether the bot has the proximity mine launcher (Team Arena).
    static let proximityLauncher = 16

    /// Whether the bot has the chain gun (Team Arena).
    static let chainGun = 17

    /// The shotgun shells.
    static let shells = 18

    /// The machine gun bullets.
    static let bullets = 19

    /// The grenades.
    static let grenades = 20

    /// The plasma gun cells.
    static let cells = 21

    /// The lightning gun ammunition.
    static let lightningAmmunition = 22

    /// The rockets.
    static let rockets = 23

    /// The railgun slugs.
    static let slugs = 24

    /// The BFG10K ammunition.
    static let bfgAmmunition = 25

    /// The nails (Team Arena).
    static let nails = 26

    /// The proximity mines (Team Arena).
    static let mines = 27

    /// The chain gun belt (Team Arena).
    static let belt = 28

    /// The health points.
    static let health = 29

    /// Whether the bot holds the personal teleporter.
    static let teleporter = 30

    /// Whether the bot holds the medkit.
    static let medkit = 31

    /// Whether the bot holds the kamikaze (Team Arena).
    static let kamikaze = 32

    /// Whether the bot holds the portal (Team Arena).
    static let portal = 33

    /// Whether the bot holds the invulnerability (Team Arena).
    static let invulnerability = 34

    /// Whether the bot has quad damage.
    static let quad = 35

    /// Whether the bot has the battle suit.
    static let environmentSuit = 36

    /// Whether the bot has haste.
    static let haste = 37

    /// Whether the bot has invisibility.
    static let invisibility = 38

    /// Whether the bot has regeneration.
    static let regeneration = 39

    /// Whether the bot has flight.
    static let flight = 40

    /// Whether the bot has the scout (Team Arena).
    static let scout = 41

    /// Whether the bot has the guard (Team Arena).
    static let guardPowerup = 42

    /// Whether the bot has the doubler (Team Arena).
    static let doubler = 43

    /// Whether the bot has the ammunition regeneration (Team Arena).
    static let ammunitionRegeneration = 44

    /// Whether the bot carries the red flag.
    static let redFlag = 45

    /// Whether the bot carries the blue flag.
    static let blueFlag = 46

    /// Whether the bot carries the neutral flag (Team Arena).
    static let neutralFlag = 47

    /// The red cubes the bot carries (Team Arena).
    static let redCube = 48

    /// The blue cubes the bot carries (Team Arena).
    static let blueCube = 49

    /// The horizontal distance to the bot's enemy, in units.
    static let enemyHorizontalDistance = 200

    /// How far the bot's enemy is above the bot, in units; negative when below.
    static let enemyHeight = 201

    /// The item index the player state's holdable item slot holds for the personal teleporter.
    static let teleporterModel: Int32 = 26

    /// The item index the player state's holdable item slot holds for the medkit.
    static let medkitModel: Int32 = 27
}
