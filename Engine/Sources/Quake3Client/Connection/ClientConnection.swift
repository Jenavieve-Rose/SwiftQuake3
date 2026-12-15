// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3FileSystem
public import Quake3Networking

/// What the client knows of its connection to a server or of the demo it plays, wiped when it disconnects
/// (`clientConnection_t`, `client.h`).
///
/// It outlives a level: a new game state clears the ``ClientLevel`` but keeps this. The reliable commands of both
/// ends live here, by sequence number, because a protocol 68 channel scrambles its packets with them.
///
/// ```swift
/// var connection = ClientConnection()
/// connection.serverCommands[1] = "cs 5 \"1\""
/// ```
public struct ClientConnection: Sendable {
    /// The player's client number on the server.
    public var clientNumber: Int32 = 0

    /// The client's ``GameClient/realTime`` when it last sent a packet, for `cl_maxpackets`.
    public var lastPacketSentTime: Int32 = 0

    /// The client's ``GameClient/realTime`` when the server was last heard from, for `cl_timeout`.
    public var lastPacketTime: Int32 = 0

    /// The server's address.
    public var serverAddress: NetworkAddress?

    /// The client's ``GameClient/realTime`` of the last `getchallenge` or `connect` packet, for resending them.
    public var connectTime: Int32 = 0

    /// How many `getchallenge` or `connect` packets were sent without an answer.
    public var connectPacketCount: Int32 = 0

    /// The last `print` packet from the server, such as why it refused the client.
    public var serverMessage = ""

    /// The server's challenge, which the `connect` packet repeats.
    public var challenge: Int32 = 0

    /// The number the server mixes into the checksums of the files and commands.
    public var checksumFeed: Int32 = 0

    /// The number of the last reliable command the client made.
    public var reliableSequence: Int32 = 0

    /// The number of the last reliable command the server said it has.
    public var reliableAcknowledge: Int32 = 0

    /// The client's reliable commands, by number.
    public var reliableCommands = ReliableCommands()

    /// The sequence number of the last message from the server.
    public var serverMessageSequence: Int32 = 0

    /// The number of the last command from the server.
    public var serverCommandSequence: Int32 = 0

    /// The number of the last command from the server that the cgame ran.
    public var lastExecutedServerCommand: Int32 = 0

    /// The server's commands, by number.
    public var serverCommands = ReliableCommands()

    /// The channel to the server, once it took the client.
    public var channel: ClientChannel?

    /// The demo that plays, if one does.
    public var demo: DemoPlayback?

    /// The demo being written, if one is.
    public var recording: DemoRecording?

    /// A Boolean value that indicates whether a recording waits for a whole snapshot before it writes messages.
    public var isDemoWaiting = false

    /// A Boolean value that indicates whether the frame after a demo loads, which id skips, has gone.
    public var isFirstDemoFrameSkipped = false

    /// The number of frames drawn while `timedemo` is on.
    public var timeDemoFrames: Int32 = 0

    /// The ``GameClient/milliseconds`` clock when `timedemo` began, 0 before.
    public var timeDemoStart: Int32 = 0

    /// The server's time of the first snapshot of a `timedemo`, which every frame adds 50 milliseconds to.
    public var timeDemoBaseTime: Int32 = 0

    /// The download that is in progress, if one is.
    public var download = DownloadState()

    /// A Boolean value that indicates whether a demo plays.
    public var isPlayingDemo: Bool { demo != nil }

    /// Creates the state of no connection.
    public init() {}
}

/// A demo file being read, one message at a time (`demofile` and `demoName` in `clientConnection_t`).
///
/// A demo is the messages the server sent, each after its sequence number and its length as 32-bit little-endian
/// numbers; a length of -1 ends it. The file stays open in the game's file system while it plays, as in id's code,
/// so that `path` lists it.
///
/// ```swift
/// let demo = DemoPlayback(name: "four.dm_68", handle: handle)
/// ```
public struct DemoPlayback: Sendable {
    /// What the demo was asked for as: the `demo` command's argument.
    public let name: String

    /// The open file.
    public let handle: GameFileHandle

    /// Creates a demo at its first message.
    ///
    /// - Parameters:
    ///   - name: The `demo` command's argument.
    ///   - handle: The file, opened for reading.
    public init(name: String, handle: GameFileHandle) {
        self.name = name
        self.handle = handle
    }
}

/// A demo being written (`demofile` and `demoName` in `clientConnection_t`).
///
/// ```swift
/// let recording = DemoRecording(name: "demo0000", handle: handle, isSinglePlayer: false)
/// ```
public struct DemoRecording: Sendable {
    /// The name given to `record`, or the `demoNNNN` that was free.
    public let name: String

    /// The open file, `demos/<name>.dm_68` under the saved folder.
    public let handle: GameFileHandle

    /// A Boolean value that indicates whether the single-player menu asked for it, which hides the notice.
    public let isSinglePlayer: Bool

    /// Creates a recording with nothing written.
    ///
    /// - Parameters:
    ///   - name: The demo's name.
    ///   - handle: The file, opened for writing.
    ///   - isSinglePlayer: Whether `ui_recordSPDemo` was set.
    public init(name: String, handle: GameFileHandle, isSinglePlayer: Bool) {
        self.name = name
        self.handle = handle
        self.isSinglePlayer = isSinglePlayer
    }
}

/// The state of a file being downloaded from the server (the download fields of `clientConnection_t`).
public struct DownloadState: Sendable {
    /// The files still to get, as `@remote@local` pairs (`downloadList`).
    public var list = ""

    /// The file's path once it is whole.
    public var name = ""

    /// The path it is written to while it comes, `<name>.tmp`, empty when nothing is coming.
    public var temporaryName = ""

    /// The number of the block expected next.
    public var block: Int32 = 0

    /// The bytes received so far.
    public var bytes: [UInt8]?

    /// The file's size as the server gave it.
    public var size: Int32 = 0

    /// A Boolean value that indicates whether the file system restarts when the downloads end.
    public var restartsFiles = false

    /// Creates the state of no download.
    public init() {}
}
