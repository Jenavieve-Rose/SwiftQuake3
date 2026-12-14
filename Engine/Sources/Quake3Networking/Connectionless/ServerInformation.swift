// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A server's main facts, for the list of servers (`SVC_Info` in `sv_main.c`, `CL_SetServerInfo` in `cl_main.c`).
///
/// ```swift
/// var information = ServerInformation()
/// information.hostName = "A server"
/// transport.send(ConnectionlessMessage.information(information.info).packet, to: client)
/// ```
public struct ServerInformation: Equatable, Sendable {
    /// What servers of protocol 71 tell besides.
    public struct Extension: Equatable, Sendable {
        /// The name of the game (`gamename`), ``ChallengeRequest/gameName`` for this one.
        public var gameName: String

        /// The number of players who aren't bots (`g_humanplayers`).
        public var humanCount: Int32

        /// A Boolean value that indicates whether a password is needed to join (`g_needpass`).
        public var needsPassword: Bool

        /// Creates the additions.
        ///
        /// - Parameters:
        ///   - gameName: The name of the game.
        ///   - humanCount: The number of players who aren't bots.
        ///   - needsPassword: `true` if a password is needed to join.
        public init(gameName: String = ChallengeRequest.gameName, humanCount: Int32, needsPassword: Bool) {
            self.gameName = gameName
            self.humanCount = humanCount
            self.needsPassword = needsPassword
        }
    }

    /// The text of the request, which the reply repeats.
    public var challenge = ""

    /// The version of the protocol.
    public var version: Int32 = NetworkProtocol.version68.rawValue

    /// The server's name.
    public var hostName = ""

    /// The map's name, without its folder.
    public var mapName = ""

    /// The number of players on places that anyone can take.
    public var clientCount: Int32 = 0

    /// The number of places that anyone can take.
    public var maximumClients: Int32 = 0

    /// The number of the kind of game.
    public var gameType: Int32 = 0

    /// A Boolean value that indicates whether clients can only use the server's archives.
    public var isPure = false

    /// The shortest delay in milliseconds that the server takes, or 0.
    public var minimumPing: Int32 = 0

    /// The longest delay in milliseconds that the server takes, or 0.
    public var maximumPing: Int32 = 0

    /// The folder of the mod that the server runs, or an empty string.
    public var gameFolder = ""

    /// What only servers of protocol 71 tell, or `nil`.
    public var additions: Extension?

    /// Creates the facts of a server that hasn't started.
    public init() {}

    /// Creates the facts in a server's reply.
    ///
    /// - Parameter info: The reply. A key that is missing gives 0 or an empty string.
    public init(info: InfoString) {
        /// Returns a key's value.
        func text(_ key: String) -> String { info.value(forKey: key) ?? "" }
        /// Returns a key's value as a number.
        func number(_ key: String) -> Int32 { text(key).integerPrefix }
        challenge = text("challenge")
        version = number("protocol")
        hostName = text("hostname")
        mapName = text("mapname")
        clientCount = number("clients")
        maximumClients = number("sv_maxclients")
        gameType = number("gametype")
        isPure = number("pure") != 0
        minimumPing = number("minPing")
        maximumPing = number("maxPing")
        gameFolder = text("game")
        if let gameName = info.value(forKey: "gamename") {
            additions = Extension(
                gameName: gameName, humanCount: number("g_humanplayers"), needsPassword: number("g_needpass") != 0)
        }
    }

    /// The facts as a reply's keys and values, in the order in which servers send them.
    ///
    /// A value that can't be in an info string, such as a name with a semicolon, is left out, as with id.
    ///
    /// - Complexity: O(*n*), where *n* is the length of all the values.
    public var info: InfoString {
        var pairs = [("challenge", challenge)]
        if let additions { pairs.append(("gamename", additions.gameName)) }
        pairs += [
            ("protocol", "\(version)"), ("hostname", hostName), ("mapname", mapName), ("clients", "\(clientCount)"),
        ]
        if let additions { pairs.append(("g_humanplayers", "\(additions.humanCount)")) }
        pairs += [
            ("sv_maxclients", "\(maximumClients)"), ("gametype", "\(gameType)"), ("pure", isPure ? "1" : "0"),
        ]
        if let additions { pairs.append(("g_needpass", additions.needsPassword ? "1" : "0")) }
        if minimumPing != 0 { pairs.append(("minPing", "\(minimumPing)")) }
        if maximumPing != 0 { pairs.append(("maxPing", "\(maximumPing)")) }
        pairs.append(("game", gameFolder))
        var info = InfoString()
        for (key, value) in pairs { try? info.setValue(value, forKey: key) }
        return info
    }
}
