// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Networking

/// What the server said the world was like at one time, as the client keeps it (`clSnapshot_t`, `client.h`).
///
/// The parser makes one from every snapshot message (``ClientLevel/snapshots``), and the cgame asks for them by
/// message number. The entities are not in it: they are ``numberOfEntities`` entries of the level's ring of parsed
/// entities, from ``firstEntity`` on.
///
/// ```swift
/// let snapshot = level.snapshots[Int(messageNumber) & ClientLevel.snapshotMask]
/// guard snapshot.isValid, snapshot.messageNumber == messageNumber else { return nil }
/// ```
public struct ClientSnapshot: Equatable, Sendable {
    /// The size of id's structure, in bytes.
    public static let layoutSize = 540

    /// Whether it was parsed from a frame the client had; an invalid one is never used.
    public var isValid = false

    /// The server's `SNAPFLAG_` bits: the rate held it back, the client is not active, the server restarted.
    public var flags: Int32 = 0

    /// The server's time it shows, in milliseconds.
    public var serverTime: Int32 = 0

    /// The sequence number of the message it came in.
    public var messageNumber: Int32 = 0

    /// The message number it was a change from, or −1 for a whole snapshot.
    public var deltaNumber: Int32 = 0

    /// The milliseconds between sending the command it answers and getting it.
    public var ping: Int32 = 0

    /// The bits of the areas the player can see into, 32 bytes.
    public var areaMask = [UInt8](repeating: 0, count: 32)

    /// The command number the server expects next (`cmdNum`; never set by id's client).
    public var commandNumber: Int32 = 0

    /// The player's state.
    public var player = PlayerState()

    /// How many entities it has.
    public var numberOfEntities: Int32 = 0

    /// The index, not yet masked, of its first entity in the ring of parsed entities.
    public var firstEntity: Int32 = 0

    /// The server command sequence when it came: commands up to this one are run before it becomes current.
    public var serverCommandNumber: Int32 = 0

    /// Creates an empty, invalid snapshot.
    public init() {}

    /// The bytes of id's structure, which the client's checksums cover.
    public var layoutBytes: [UInt8] {
        func word(_ value: Int32) -> [UInt8] {
            let bits = UInt32(bitPattern: value)
            return [UInt8(bits & 0xff), UInt8(bits >> 8 & 0xff), UInt8(bits >> 16 & 0xff), UInt8(bits >> 24)]
        }
        var bytes = [isValid ? 1 : 0, flags, serverTime, messageNumber, deltaNumber, ping].flatMap(word)
        bytes += areaMask + word(commandNumber) + player.layoutBytes
        bytes += [numberOfEntities, firstEntity, serverCommandNumber].flatMap(word)
        return bytes
    }
}
