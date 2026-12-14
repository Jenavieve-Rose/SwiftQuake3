// SPDX-License-Identifier: GPL-2.0-or-later

/// What fills a brush (`CONTENTS_*`, `surfaceflags.h`).
///
/// The map compiler took them from the material scripts and stored them with each of a map's materials. The
/// game also gives them to its entities, and every trace has a mask of the contents that stop it.
///
/// ```swift
/// if contents.contains(.water) { swim() }
/// ```
public struct ContentFlags: OptionSet, Hashable, Sendable {
    /// id's bits, as map files store them.
    public let rawValue: UInt32

    /// Creates a set from id's bits.
    ///
    /// Bits without a name are kept.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    /// Nothing can be inside it (`CONTENTS_SOLID`).
    public static let solid = ContentFlags(rawValue: 0x1)

    /// It is lava (`CONTENTS_LAVA`).
    public static let lava = ContentFlags(rawValue: 0x8)

    /// It is slime (`CONTENTS_SLIME`).
    public static let slime = ContentFlags(rawValue: 0x10)

    /// It is water (`CONTENTS_WATER`).
    public static let water = ContentFlags(rawValue: 0x20)

    /// It is filled with fog (`CONTENTS_FOG`).
    public static let fog = ContentFlags(rawValue: 0x40)

    /// Bots of the first team keep out (`CONTENTS_NOTTEAM1`).
    public static let notTeam1 = ContentFlags(rawValue: 0x80)

    /// Bots of the second team keep out (`CONTENTS_NOTTEAM2`).
    public static let notTeam2 = ContentFlags(rawValue: 0x100)

    /// It doesn't block bots (`CONTENTS_NOBOTCLIP`).
    public static let noBotClip = ContentFlags(rawValue: 0x200)

    /// It divides two areas, as a door does (`CONTENTS_AREAPORTAL`).
    public static let areaPortal = ContentFlags(rawValue: 0x8000)

    /// It blocks players only (`CONTENTS_PLAYERCLIP`).
    public static let playerClip = ContentFlags(rawValue: 0x1_0000)

    /// It blocks monsters (`CONTENTS_MONSTERCLIP`).
    ///
    /// Nothing in the game uses it.
    public static let monsterClip = ContentFlags(rawValue: 0x2_0000)

    /// It is a teleporter, for bots (`CONTENTS_TELEPORTER`).
    public static let teleporter = ContentFlags(rawValue: 0x4_0000)

    /// It is a jump pad, for bots (`CONTENTS_JUMPPAD`).
    public static let jumpPad = ContentFlags(rawValue: 0x8_0000)

    /// It divides two of the bots' clusters (`CONTENTS_CLUSTERPORTAL`).
    public static let clusterPortal = ContentFlags(rawValue: 0x10_0000)

    /// Bots shouldn't enter it (`CONTENTS_DONOTENTER`).
    public static let doNotEnter = ContentFlags(rawValue: 0x20_0000)

    /// It blocks bots (`CONTENTS_BOTCLIP`).
    public static let botClip = ContentFlags(rawValue: 0x40_0000)

    /// It belongs to something that moves, for bots (`CONTENTS_MOVER`).
    public static let mover = ContentFlags(rawValue: 0x80_0000)

    /// It marked the centre of a turning entity for the map compiler (`CONTENTS_ORIGIN`).
    public static let origin = ContentFlags(rawValue: 0x100_0000)

    /// It is a living player (`CONTENTS_BODY`).
    ///
    /// Only the game sets it.
    public static let body = ContentFlags(rawValue: 0x200_0000)

    /// It is a corpse (`CONTENTS_CORPSE`).
    ///
    /// Only the game sets it.
    public static let corpse = ContentFlags(rawValue: 0x400_0000)

    /// The map compiler left it out of the tree (`CONTENTS_DETAIL`).
    public static let detail = ContentFlags(rawValue: 0x800_0000)

    /// The map compiler split the tree by it (`CONTENTS_STRUCTURAL`).
    public static let structural = ContentFlags(rawValue: 0x1000_0000)

    /// Surfaces inside it were kept by the map compiler (`CONTENTS_TRANSLUCENT`).
    public static let translucent = ContentFlags(rawValue: 0x2000_0000)

    /// It is a trigger (`CONTENTS_TRIGGER`).
    ///
    /// Only the game sets it.
    public static let trigger = ContentFlags(rawValue: 0x4000_0000)

    /// Items and bodies that fall into it are removed (`CONTENTS_NODROP`).
    public static let noDrop = ContentFlags(rawValue: 0x8000_0000)
}
