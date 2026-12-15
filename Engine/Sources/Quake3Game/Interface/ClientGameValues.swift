// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Networking

/// A snapshot as the `cgame` module receives one (`snapshot_t`, `cg_public.h`).
///
/// The client answers ``ClientGameServices/snapshot(_:)`` with one built from its parsed frames: the player's
/// state and the entities the server sent, at most 256 of them, as `CL_GetSnapshot` copies them.
///
/// ```swift
/// if let snapshot = try services.snapshot(number) { process(snapshot.entities) }
/// ```
public struct ClientGameSnapshot: Equatable, Sendable {
    /// The `SNAPFLAG_*` bits: whether the server is rate limited, not active, or the player went through a
    /// teleporter or respawned since the last one.
    public var flags: Int32

    /// The round-trip time of the user command this snapshot answers, in milliseconds.
    public var ping: Int32

    /// The server's time when it made the snapshot, in milliseconds.
    public var serverTime: Int32

    /// One bit for each area of the map: whether the player's view reaches it.
    public var areaMask: [UInt8]

    /// The state of the player the snapshot is for, or of the player being followed.
    public var player: PlayerState

    /// The entities the player could see, in increasing number.
    public var entities: [EntityState]

    /// The number of the last server command sent with or before this snapshot.
    public var serverCommandSequence: Int32

    /// Creates a snapshot.
    ///
    /// - Parameters:
    ///   - flags: The `SNAPFLAG_*` bits.
    ///   - ping: The round-trip time in milliseconds.
    ///   - serverTime: The server's time in milliseconds.
    ///   - areaMask: The 32 bytes of the visible areas.
    ///   - player: The player's state.
    ///   - entities: The visible entities.
    ///   - serverCommandSequence: The last server command's number.
    public init(
        flags: Int32, ping: Int32, serverTime: Int32, areaMask: [UInt8], player: PlayerState,
        entities: [EntityState], serverCommandSequence: Int32
    ) {
        self.flags = flags
        self.ping = ping
        self.serverTime = serverTime
        self.areaMask = areaMask
        self.player = player
        self.entities = entities
        self.serverCommandSequence = serverCommandSequence
    }
}

/// The size of the window the `cgame` module draws into (`vidWidth` and `vidHeight` of `glconfig_t`).
///
/// The module scales its 640 × 480 layout to it; the client answers ``ClientGameServices/screenSize()`` from its
/// renderer's configuration.
///
/// ```swift
/// let size = services.screenSize()
/// let scale = Float(size.width) / 640
/// ```
public struct ScreenSize: Equatable, Sendable {
    /// The width in pixels.
    public var width: Int32

    /// The height in pixels.
    public var height: Int32

    /// Creates a size.
    ///
    /// - Parameters:
    ///   - width: The width in pixels.
    ///   - height: The height in pixels.
    public init(width: Int32, height: Int32) {
        self.width = width
        self.height = height
    }
}
