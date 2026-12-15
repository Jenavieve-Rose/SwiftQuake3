// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Networking

/// How far a client slot is in joining the game (`clientState_t`, `server.h`).
enum ClientConnection: Int, Comparable, Sendable {
    /// The slot can be given to a new client.
    case free = 0

    /// The client left, and the slot waits a little before it is given out, so that late packets aren't taken for a
    /// new client's.
    case zombie = 1

    /// The client has a connection and may not have the game state yet.
    case connected = 2

    /// The client has the game state and waits for its first snapshot.
    case primed = 3

    /// The client is in the game.
    case active = 4

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A slot for a client of the server (`client_t`, `server.h`).
///
/// The server has one for each of `sv_maxclients`, made when it starts. A slot's number is its client's number
/// in the game. A new connection replaces the whole slot with a fresh one (`SV_DirectConnect`), so every number
/// here starts again at its first value; a bot's slot only changes the few that `SV_BotAllocateClient` sets.
///
/// The channel holds the reliable commands the server sent (``channel``'s `sentCommands`) and the last command
/// the client sent, because both scramble the channel's packets. ``reliableSequence``, ``reliableAcknowledge`` and
/// ``reliableSent`` count those commands: the client has the ones up to ``reliableAcknowledge``, and each message
/// carries the ones after it.
///
/// ```swift
/// var client = ServerClient(address: .loopback, port: 1001, challenge: 0)
/// client.userInfo = "\\name\\Visor"
/// ```
struct ServerClient: Sendable {
    /// How far the client is in joining.
    var connection = ClientConnection.free

    /// The client's settings as an info string, up to 1,023 bytes (`userinfo`).
    var userInfo = ""

    /// The client's name from ``userInfo``, up to 31 bytes.
    var name = ""

    /// Where the client's packets come from (`netchan.remoteAddress`).
    ///
    /// A slot that never had a connection reads as a bot's, as id's zeroed address does.
    var address = NetworkAddress.bot

    /// The client's channel, with the reliable commands sent to it and the last one it sent (`netchan`,
    /// `reliableCommands`, `lastClientCommandString`).
    var channel: ServerChannel

    /// The number the client gave when it asked for its connection.
    var challenge: Int32 = 0

    /// A Boolean value that indicates whether the client has an entity in the game, which the server writes in
    /// when the client connects or enters (`gentity`).
    var hasEntity = false

    /// A Boolean value that indicates whether the client's archives passed the pure check (`pureAuthentic`).
    var isPureAuthentic = false

    /// A Boolean value that indicates whether the client sent its archives' checksums for this game state
    /// (`gotCP`).
    var hasSentPureChecksums = false

    /// The number of the last reliable command sent to the client.
    var reliableSequence: Int32 = 0

    /// The number of the last reliable command the client says it has.
    var reliableAcknowledge: Int32 = 0

    /// The number of the last reliable command put in a message, which ``reliableSequence`` was then.
    var reliableSent: Int32 = 0

    /// The number of the last command from the client that the server carried out.
    var lastClientCommand: Int32 = 0

    /// The number of the last message from the server that the client says it has.
    var messageAcknowledge: Int32 = 0

    /// The channel sequence of the message that carried the last game state, or −1 before one is sent.
    var gamestateMessageNum: Int32 = 0

    /// The message the next snapshot is a change from, or −1 to send it whole.
    var deltaMessage: Int32 = 0

    /// The last command the client moved by, which the game reads when the client thinks (`lastUsercmd`).
    var lastCommand = UserCommand()

    /// The server time, in milliseconds, of the last packet from the client.
    var lastPacketTime: Int32 = 0

    /// The server time, in milliseconds, when the client last connected.
    var lastConnectTime: Int32 = 0

    /// The server time, in milliseconds, at which the next snapshot may be sent.
    var nextSnapshotTime: Int32 = 0

    /// A Boolean value that indicates whether the last message waited for the client's rate rather than its
    /// number of snapshots a second.
    var isRateDelayed = false

    /// How many checks in a row found the client silent for too long.
    var timeoutCount: Int32 = 0

    /// The client's ping in milliseconds, worked out each frame from the messages it acknowledged; 999 when it
    /// isn't in the world or acknowledged none, and 0 for a bot (`cl->ping`).
    var ping: Int32 = 0

    /// The server time, in milliseconds, before which a command from the client is held back as flooding.
    var nextReliableTime: Int32 = 0

    /// The most bytes a second the client wants to receive.
    var rate: Int32 = 0

    /// The milliseconds between the client's snapshots.
    var snapshotMsec: Int32 = 0

    /// What the server knows about each of the last 32 messages it sent, by channel sequence (`frames`).
    var frames = [ClientFrame](repeating: ClientFrame(), count: ClientFrame.count)

    /// Creates a free slot that has never had a connection.
    init() {
        channel = ServerChannel(version: .version68, port: 0, challenge: 0)
    }

    /// Creates the slot of a client that is connecting.
    ///
    /// - Parameters:
    ///   - address: Where the client's packets come from.
    ///   - port: The number the client gave to tell its packets apart from others from the same address (`qport`).
    ///   - challenge: The number the client gave when it asked for its connection.
    init(address: NetworkAddress, port: UInt16, challenge: Int32) {
        self.address = address
        self.challenge = challenge
        channel = ServerChannel(version: .version68, port: port, challenge: challenge)
    }

    /// The command for the client with a number, from those the server keeps.
    ///
    /// - Parameter number: The command's number; only its last six bits are used.
    subscript(command number: Int32) -> String {
        get { channel.sentCommands[number] }
        set { channel.sentCommands[number] = newValue }
    }

    /// The size of an info string's buffer, with its zero byte (`MAX_INFO_STRING`, `q_shared.h`).
    static let userInfoCapacity = 1024

    /// The size of a name's buffer, with its zero byte (`MAX_NAME_LENGTH`, `q_shared.h`).
    static let nameCapacity = 32
}

/// What the server knows about one message it sent a client (`clientSnapshot_t`, `server.h`).
///
/// A client has ``count`` frames, used in turn by the channel's outgoing sequence. A snapshot fills in the player's
/// state, the areas and the entities, and a later snapshot can be sent as the changes from one the client says it
/// has. A frame built for a client with no entity yet keeps what it held, as id's does. The client's ping comes from
/// the times.
///
/// ```swift
/// let frame = clients[client].frames[Int(sequence) & (ClientFrame.count - 1)]
/// ```
struct ClientFrame: Sendable {
    /// The number of messages the server remembers, a power of two (`PACKET_BACKUP`, `qcommon.h`).
    static let count = 32

    /// The size of the message in bytes, without the end byte the channel adds.
    var messageSize: Int32 = 0

    /// The server time, in milliseconds, when the message was sent.
    var messageSent: Int32 = 0

    /// The server time, in milliseconds, when the client said it had the message, or −1 before then.
    var messageAcknowledged: Int32 = 0

    /// The number of bytes of ``hiddenAreas`` that are sent (`areabytes`).
    var areaByteCount = 0

    /// A bit for each area the client can't see into, the lowest bit of the first byte for area 0 (`areabits`).
    var hiddenAreas = [UInt8](repeating: 0, count: SnapshotBuilder.areaByteLimit)

    /// The client's player as the game left it when the snapshot was built (`ps`).
    var player = PlayerState()

    /// The entities the client was shown, in increasing order of number.
    var entities: [EntityState] = []

    /// The number the shared ring gave the first of ``entities`` (`first_entity`), which says whether the frame
    /// is still recent enough to send changes against.
    var firstEntity = 0
}
