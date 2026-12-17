// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/botlib.h (`BLERR_*`)

/// The answer of one of the bot library's calls that set it up or run it (`BLERR_*`, `botlib.h`).
///
/// The game module receives the raw value as the call's result: 0 for success, and a number for each way the
/// library can fail. The library prints why before it answers, so the game only checks for 0.
///
/// ```swift
/// let status = try library.setUp(world: world)
/// guard status == .noError else { return status.rawValue }
/// ```
public enum BotLibraryStatus: Int32, Sendable, CaseIterable {
    /// The call worked (`BLERR_NOERROR`).
    case noError = 0

    /// The library was used before it was set up (`BLERR_LIBRARYNOTSETUP`).
    case libraryNotSetUp = 1

    /// An entity's number is out of range (`BLERR_INVALIDENTITYNUMBER`).
    case invalidEntityNumber = 2

    /// The map has no area awareness file (`BLERR_NOAASFILE`).
    case noAASFile = 3

    /// The area awareness file can't be opened (`BLERR_CANNOTOPENAASFILE`).
    case cannotOpenAASFile = 4

    /// The area awareness file doesn't start with its identifier (`BLERR_WRONGAASFILEID`).
    case wrongAASFileIdentifier = 5

    /// The area awareness file has a version the library can't read (`BLERR_WRONGAASFILEVERSION`).
    case wrongAASFileVersion = 6

    /// A lump of the area awareness file can't be read (`BLERR_CANNOTREADAASLUMP`).
    case cannotReadAASLump = 7

    /// The initial chats can't be loaded (`BLERR_CANNOTLOADICHAT`).
    case cannotLoadInitialChats = 8

    /// The item weights can't be loaded (`BLERR_CANNOTLOADITEMWEIGHTS`).
    case cannotLoadItemWeights = 9

    /// The item configuration can't be loaded (`BLERR_CANNOTLOADITEMCONFIG`).
    case cannotLoadItemConfiguration = 10

    /// The weapon weights can't be loaded (`BLERR_CANNOTLOADWEAPONWEIGHTS`).
    case cannotLoadWeaponWeights = 11

    /// The weapon configuration can't be loaded (`BLERR_CANNOTLOADWEAPONCONFIG`).
    case cannotLoadWeaponConfiguration = 12
}
