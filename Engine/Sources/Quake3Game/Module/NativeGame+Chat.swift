// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

/// Who a chat or voice message goes to (`SAY_ALL`, `SAY_TEAM` and `SAY_TELL`, `g_local.h`).
///
/// A team message outside a team game goes to everyone. Each mode has its own colour, which the message
/// carries as a colour code.
///
/// ```swift
/// try game.say("hello", from: 0, to: nil, mode: .all)
/// ```
enum ChatMode: Int32 {
    /// Everyone (`SAY_ALL`).
    case all = 0

    /// The sender's team (`SAY_TEAM`).
    case team = 1

    /// One client (`SAY_TELL`).
    case tell = 2

    /// The colour digit the message is drawn in: green, cyan or magenta.
    var colour: UInt8 {
        switch self {
        case .all: UInt8(ascii: "2")
        case .team: UInt8(ascii: "5")
        case .tell: UInt8(ascii: "6")
        }
    }
}

extension NativeGame {
    /// The longest chat message, its terminating zero included (`MAX_SAY_TEXT`, `q_shared.h`).
    static let sayCapacity = 150

    /// The byte that ends the sender's name in a chat line, which the client draws as a colon's padding (`EC`).
    static let chatEscape = "\u{19}"

    /// Returns text formatted as `Com_sprintf` formats it into a buffer of `capacity` bytes, printing a warning
    /// when it doesn't fit (`Com_sprintf`, `q_shared.c`).
    ///
    /// ```swift
    /// game.formatted(capacity: 64, "%s^7: ", .string(name))
    /// ```
    ///
    /// - Parameters:
    ///   - capacity: The buffer's size, its terminating zero included.
    ///   - format: The format, as the bytecode's `vsprintf` reads it.
    ///   - arguments: The values the format reads.
    /// - Returns: The text, cut to `capacity - 1` bytes.
    func formatted(capacity: Int, _ format: String, _ arguments: QVMArgument...) -> String {
        let text = QVMFormat.format(format, arguments: arguments)
        let length = text.gameBytes.count
        if length >= capacity {
            print("Com_sprintf: overflow of %i in %i\n", .integer(Int32(length)), .integer(Int32(capacity)))
        }
        return String(gameBytes: text.gameBytes.prefix(capacity - 1))
    }

    /// Returns `true` if two entities are clients on the same team of a team game; otherwise, `false`
    /// (`OnSameTeam`, `g_team.c`).
    ///
    /// - Parameters:
    ///   - first: One entity.
    ///   - second: The other.
    /// - Returns: Whether they are team-mates.
    func areTeamMates(_ first: Int, _ second: Int) -> Bool {
        guard let one = entities[first].client, let other = entities[second].client,
            variable(.gameType).integer >= GameType.team.rawValue
        else { return false }
        return clients[one].session.team == clients[other].session.team
    }

    /// Sends a chat message from a client to everyone `mode` allows, or to one target, and logs it (`G_Say`,
    /// `g_cmds.c`).
    ///
    /// The message is cut to 149 bytes. A dedicated server also prints it.
    ///
    /// - Parameters:
    ///   - text: The message.
    ///   - number: The sender's entity.
    ///   - target: The one entity to send it to, or `nil` for everyone the mode allows.
    ///   - mode: Who it is for.
    /// - Throws: `EngineError` when the server stops the module or can't test a location's visibility.
    mutating func say(_ text: String, from number: Int, to target: Int?, mode: ChatMode) throws(EngineError) {
        guard let client = entities[number].client else { return }
        let isTeamGame = variable(.gameType).integer >= GameType.team.rawValue
        let mode = !isTeamGame && mode == .team ? .all : mode
        let netName = QVMArgument.string(clients[client].persistent.netName)
        let escape = Self.chatEscape
        let name: String
        switch mode {
        case .all:
            try logPrint("say: %s: %s\n", netName, .string(text))
            name = formatted(capacity: 64, "%s^7\(escape): ", netName)
        case .team:
            try logPrint("sayteam: %s: %s\n", netName, .string(text))
            if let location = try locationText(of: number) {
                name = formatted(capacity: 64, "\(escape)(%s^7\(escape)) (%s)\(escape): ", netName, .string(location))
            } else {
                name = formatted(capacity: 64, "\(escape)(%s^7\(escape))\(escape): ", netName)
            }
        case .tell:
            if let target, isTeamGame, let other = entities[target].client,
                clients[other].session.team == clients[client].session.team,
                let location = try locationText(of: number)
            {
                name = formatted(capacity: 64, "\(escape)[%s^7\(escape)] (%s)\(escape): ", netName, .string(location))
            } else {
                name = formatted(capacity: 64, "\(escape)[%s^7\(escape)]\(escape): ", netName)
            }
        }
        let message = String(gameBytes: text.gameBytes.prefix(Self.sayCapacity - 1))
        if let target { return try sayTo(target, from: number, mode: mode, name: name, message: message) }
        if variable(.dedicated).integer != 0 { print("%s%s\n", .string(name), .string(message)) }
        for other in 0..<level.maximumClients {
            try sayTo(other, from: number, mode: mode, name: name, message: message)
        }
    }

    /// Sends a chat line to one connected client, unless the mode or a tournament keeps it from that client
    /// (`G_SayTo`, `g_cmds.c`).
    ///
    /// In a tournament the two players hear no one who isn't playing.
    ///
    /// - Parameters:
    ///   - other: The receiving entity.
    ///   - number: The sender's entity.
    ///   - mode: Who the message is for.
    ///   - name: The sender's name as the line shows it.
    ///   - message: The message.
    /// - Throws: `EngineError` when the server stops the module.
    private mutating func sayTo(
        _ other: Int, from number: Int, mode: ChatMode, name: String, message: String
    ) throws(EngineError) {
        guard entities[other].isInUse, let receiver = entities[other].client, let sender = entities[number].client,
            clients[receiver].persistent.connection == .connected
        else { return }
        if mode == .team && !areTeamMates(number, other) { return }
        let free = Team.free.rawValue
        if variable(.gameType).integer == GameType.tournament.rawValue
            && clients[receiver].session.team == free && clients[sender].session.team != free
        {
            return
        }
        let text = QVMFormat.format(
            "%s \"%s^%c%s\"", .string(mode == .team ? "tchat" : "chat"), .string(name),
            .integer(Int32(mode.colour)), .string(message))
        try services.sendServerCommand(text, to: other, in: &self)
    }

    /// Runs `say` or `say_team`: the words from `start` on as one message (`Cmd_Say_f`, `g_cmds.c`).
    ///
    /// - Parameters:
    ///   - number: The sender's entity.
    ///   - mode: Who it is for.
    ///   - includesCommand: Whether the command's own name is part of the message, as in the intermission.
    /// - Throws: `EngineError` as ``say(_:from:to:mode:)`` does.
    mutating func runSay(_ number: Int, mode: ChatMode, includesCommand: Bool) throws(EngineError) {
        if services.argumentCount < 2 && !includesCommand { return }
        try say(concatenatedArguments(from: includesCommand ? 0 : 1), from: number, to: nil, mode: mode)
    }

    /// Runs `tell`: a message to one client by number, echoed to the sender unless it is a bot (`Cmd_Tell_f`,
    /// `g_cmds.c`).
    ///
    /// - Parameter number: The sender's entity.
    /// - Throws: `EngineError` as ``say(_:from:to:mode:)`` does.
    mutating func runTell(_ number: Int) throws(EngineError) {
        guard services.argumentCount >= 2, let client = entities[number].client else { return }
        let target = Int(QVMLibrary.integer(from: argument(1, capacity: Self.tokenCapacity)))
        guard target >= 0, target < level.maximumClients, entities[target].isInUse,
            let other = entities[target].client
        else { return }
        let text = concatenatedArguments(from: 2)
        try logPrint(
            "tell: %s to %s: %s\n", .string(clients[client].persistent.netName),
            .string(clients[other].persistent.netName), .string(text))
        try say(text, from: number, to: target, mode: .tell)
        if number != target && !entities[number].shared.serverFlags.contains(.bot) {
            try say(text, from: number, to: number, mode: .tell)
        }
    }
}
