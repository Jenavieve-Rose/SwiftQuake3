// SPDX-License-Identifier: GPL-2.0-or-later

/// Something a player can pick up: a weapon, ammunition, armour, health, a powerup, a held item or a flag
/// (`gitem_t`, `bg_public.h`).
///
/// The game and clients share one list, ``all``, and refer to an item by its place in it: an item entity's
/// `modelIndex` and a player's ``PlayerStatistic/holdableItem`` are such numbers. The first entry is empty. The
/// list is the base game's, in id's order (`bg_itemlist`, `bg_misc.c`); *Team Arena*'s items aren't in it.
///
/// ```swift
/// let medkit = GameItem.all[GameItem.index(holding: .medkit) ?? 0]
/// print(medkit.pickupName ?? "")  // "Medkit"
/// ```
public struct GameItem: Equatable, Sendable {
    /// The class name a map's entity spawns the item with, or `nil` for the empty first entry (`classname`).
    public let className: String?

    /// The sound of picking it up, or `nil` for none (`pickup_sound`).
    public let pickupSound: String?

    /// The models drawn for it in the world, from one to four (`world_model`).
    public let models: [String]

    /// The image shown for it on the status bar (`icon`).
    public let icon: String?

    /// The name shown when it is picked up, which the `give` command also takes (`pickup_name`).
    public let pickupName: String?

    /// How much it gives: rounds, armour, health or seconds of a powerup (`quantity`).
    public let quantity: Int32

    /// What sort of item it is (`giType`).
    public let kind: ItemKind

    /// The raw value of the ``Weapon``, ``Powerup`` or ``HoldableItem`` it is, as its ``kind`` says (`giTag`).
    public let tag: Int32

    /// The sounds to load ahead for it, separated by spaces (`sounds`).
    public let sounds: String

    /// Creates an item of the list.
    ///
    /// - Parameters:
    ///   - className: The class name, or `nil` for the empty entry.
    ///   - pickupSound: The pickup sound, or `nil`.
    ///   - models: The world models.
    ///   - icon: The icon, or `nil`.
    ///   - pickupName: The pickup name, or `nil`.
    ///   - quantity: How much it gives.
    ///   - kind: Its sort.
    ///   - tag: The raw value of what it is.
    ///   - sounds: The sounds to load ahead.
    init(
        _ className: String?, _ pickupSound: String?, _ models: [String], _ icon: String?, _ pickupName: String?,
        _ quantity: Int32, _ kind: ItemKind, _ tag: Int32, sounds: String = ""
    ) {
        self.className = className
        self.pickupSound = pickupSound
        self.models = models
        self.icon = icon
        self.pickupName = pickupName
        self.quantity = quantity
        self.kind = kind
        self.tag = tag
        self.sounds = sounds
    }
}
