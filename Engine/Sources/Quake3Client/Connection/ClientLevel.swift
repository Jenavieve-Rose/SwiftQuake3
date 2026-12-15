// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
public import Quake3Networking

/// What the client knows of the level it is on, wiped for each game state (`clientActive_t`, `client.h`).
///
/// The parser fills the snapshots and the ring of parsed entities; the input code fills the commands; the cgame
/// reads both through its system calls. Every ring is indexed by a number that only grows, masked to the ring's
/// size, so an old number can be recognised as cycled out.
///
/// ```swift
/// var level = ClientLevel()
/// level.snapshots[Int(level.snapshot.messageNumber) & ClientLevel.snapshotMask] = level.snapshot
/// ```
public struct ClientLevel: Sendable {
    /// The number of snapshots kept (`PACKET_BACKUP`).
    public static let snapshotCount = 32

    /// The mask that turns a message number into a slot of ``snapshots`` (`PACKET_MASK`).
    public static let snapshotMask = snapshotCount - 1

    /// The number of parsed entities kept (`MAX_PARSE_ENTITIES`).
    public static let parsedEntityCount = 2048

    /// The number of commands kept (`CMD_BACKUP`).
    public static let commandCount = 64

    /// The mask that turns a command number into a slot of ``commands`` (`CMD_MASK`).
    public static let commandMask = commandCount - 1

    /// How many frames in a row the server has said nothing for longer than `cl_timeout`.
    public var timeoutCount = 0

    /// The latest valid snapshot.
    public var snapshot = ClientSnapshot()

    /// The server's time the cgame is drawing, in milliseconds.
    public var serverTime: Int32 = 0

    /// The ``serverTime`` of the last frame, which it never goes below.
    public var oldServerTime: Int32 = 0

    /// The server's time of the snapshot that was current in the last frame.
    public var oldFrameServerTime: Int32 = 0

    /// The difference between the server's clock and the client's ``GameClient/realTime``.
    public var serverTimeDelta: Int32 = 0

    /// A Boolean value that indicates whether the last frame drew past the latest snapshot.
    public var extrapolatedSnapshot = false

    /// A Boolean value that indicates whether a snapshot arrived since the clock was last adjusted.
    public var hasNewSnapshots = false

    /// The configuration strings.
    public var gameState = GameStateText()

    /// The map's path, `maps/<name>.bsp`, set when the cgame starts.
    public var mapPath = ""

    /// The number of entities parsed so far, which is the index of the next one in ``parsedEntities``.
    public var parsedEntityNumber: Int32 = 0

    /// The mouse movement of the last two frames, across, for `m_filter`.
    public var mouseX: SIMD2<Int32> = .zero

    /// The mouse movement of the last two frames, down, for `m_filter`.
    public var mouseY: SIMD2<Int32> = .zero

    /// Which of the two mouse slots this frame fills.
    public var mouseIndex = 0

    /// The joystick's axes, -127 to 127 (`MAX_JOYSTICK_AXIS`).
    public var joystickAxes = [Int32](repeating: 0, count: 6)

    /// The weapon the cgame wants, sent in every command (`cgameUserCmdValue`).
    public var cgameCommandValue: Int32 = 0

    /// The scale the cgame puts on the mouse, for zooming (`cgameSensitivity`).
    public var cgameSensitivity: Float = 0

    /// The commands made, by number masked with ``commandMask``.
    public var commands = [UserCommand](repeating: UserCommand(), count: commandCount)

    /// The number of the last command made.
    public var commandNumber: Int32 = 0

    /// What was in each packet sent, by outgoing sequence masked with ``snapshotMask`` (`outPacket_t`).
    public var sentPackets = [SentPacket](repeating: SentPacket(), count: snapshotCount)

    /// The server's identity of the level, which every packet repeats so that old ones can be dropped.
    public var serverID: Int32 = 0

    /// Where the player looks, in degrees, before the server's delta angles are added.
    public var viewAngles = Vector3()

    /// The entities of the game state, by number: what the first snapshot of an entity changes.
    public var baselines = [EntityState](repeating: EntityState(), count: EntityState.maximumCount)

    /// The ring of parsed entities, by parse number masked to its size.
    public var parsedEntities = [EntityState](repeating: EntityState(), count: parsedEntityCount)

    /// The snapshots, by message number masked with ``snapshotMask``.
    public var snapshots = [ClientSnapshot](repeating: ClientSnapshot(), count: snapshotCount)

    /// Creates the state of no level.
    public init() {}

    /// Returns the parsed entity with `number`, which must still be in the ring.
    ///
    /// - Parameter number: The parse number.
    /// - Returns: The entity.
    public func parsedEntity(_ number: Int32) -> EntityState {
        parsedEntities[Int(number) & (Self.parsedEntityCount - 1)]
    }
}

/// What the client remembers of a packet it sent, to work out the ping (`outPacket_t`, `client.h`).
public struct SentPacket: Equatable, Sendable {
    /// The number of the last command in it.
    public var commandNumber: Int32 = 0

    /// The server's time of that command.
    public var serverTime: Int32 = 0

    /// The client's ``GameClient/realTime`` when it was sent.
    public var realTime: Int32 = 0

    /// Creates the record of no packet.
    public init() {}
}
