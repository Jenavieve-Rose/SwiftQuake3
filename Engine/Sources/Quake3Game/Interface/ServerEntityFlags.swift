// SPDX-License-Identifier: GPL-2.0-or-later
/// What the server has to do differently for an entity (`svFlags`, `g_public.h`).
///
/// The game module sets them; the server reads them as it links entities, traces and builds snapshots.
///
/// ```swift
/// entity.shared.flags.insert(.noClient)
/// ```
public struct ServerEntityFlags: OptionSet, Sendable {
    /// The flags as bits.
    public let rawValue: Int32

    /// Creates flags from their bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// The entity is never sent to clients (`SVF_NOCLIENT`).
    public static let noClient = ServerEntityFlags(rawValue: 0x1)

    /// The entity is sent only to the clients whose bits are set in its single client number, for clients 0 to 31
    /// (`SVF_CLIENTMASK`).
    public static let clientMask = ServerEntityFlags(rawValue: 0x2)

    /// The entity is a bot (`SVF_BOT`).
    public static let bot = ServerEntityFlags(rawValue: 0x8)

    /// The entity is sent to every client, wherever it is (`SVF_BROADCAST`).
    public static let broadcast = ServerEntityFlags(rawValue: 0x20)

    /// A client that sees the entity also sees what is visible from its second origin, the portal's camera
    /// (`SVF_PORTAL`).
    public static let portal = ServerEntityFlags(rawValue: 0x40)

    /// The server takes the entity's place from its current origin, not its trajectory, as missiles want
    /// (`SVF_USE_CURRENT_ORIGIN`).
    public static let useCurrentOrigin = ServerEntityFlags(rawValue: 0x80)

    /// The entity is sent only to its single client (`SVF_SINGLECLIENT`).
    public static let singleClient = ServerEntityFlags(rawValue: 0x100)

    /// The entity's client gets no changes of the server information (`SVF_NOSERVERINFO`).
    public static let noServerInformation = ServerEntityFlags(rawValue: 0x200)

    /// Collision uses a capsule instead of a box (`SVF_CAPSULE`).
    public static let capsule = ServerEntityFlags(rawValue: 0x400)

    /// The entity is sent to every client but its single client (`SVF_NOTSINGLECLIENT`).
    public static let notSingleClient = ServerEntityFlags(rawValue: 0x800)
}
