// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The longest text a command line can hold, its terminating zero included (`MAX_STRING_CHARS`).
    static let commandCapacity = 1024

    /// Runs a server console command the engine doesn't know (`ConsoleCommand`, `g_svcmds.c`).
    ///
    /// On a dedicated server anything else is said to every player, as id's does.
    ///
    /// - Returns: `true` if the module ran it; otherwise, `false`.
    /// - Throws: `EngineError` when an engine call fails, and `EngineError.drop` for `addbot` and `botlist`, which
    ///   need Phase 14's bot library.
    mutating func runConsoleCommand() throws(EngineError) -> Bool {
        let name = argument(0, capacity: Self.tokenCapacity).lowercasedASCII
        switch name {
        case "entitylist": listEntities()
        case "forceteam":
            guard let client = clientForConsole(argument(1, capacity: Self.tokenCapacity)) else { return true }
            try setTeam(of: client, to: argument(2, capacity: Self.tokenCapacity))
        case "abort_podium": abortPodium()
        case "addbot", "botlist": throw .drop("The bot library comes in Phase 14: \(name)")
        case "game_memory":
            print(
                "Game memory status: %i out of %i bytes allocated\n", .integer(Int32(allocatedBytes)),
                .integer(Int32(Self.poolSize)))
        case "addip":
            guard services.argumentCount >= 2 else {
                print("Usage:  addip <ip-mask>\n")
                return true
            }
            try addIP(argument(1, capacity: Self.tokenCapacity))
        case "removeip": try removeIP()
        case "listip": services.executeConsoleText("g_banIPs\n", timing: .now)
        default:
            guard variable(.dedicated).integer != 0 else { return false }
            let text = concatenatedArguments(from: name == "say" ? 1 : 0)
            try services.sendServerCommand(QVMFormat.format("print \"server: %s\"", .string(text)), to: nil, in: &self)
        }
        return true
    }

    /// Takes an address off the ban list (`Svcmd_RemoveIP_f`, `g_svcmds.c`).
    ///
    /// - Throws: `EngineError` when `g_banIPs` can't be set.
    private mutating func removeIP() throws(EngineError) {
        guard services.argumentCount >= 2 else {
            print("Usage:  sv removeip <ip-mask>\n")
            return
        }
        let address = argument(1, capacity: Self.tokenCapacity)
        guard let removed = filter(for: address) else { return }
        guard let index = ipFilters.firstIndex(where: { $0 == removed }) else {
            print("Didn't find %s.\n", .string(address))
            return
        }
        ipFilters[index].compare = IPFilter.free
        print("Removed.\n")
        try updateIPBans()
    }

    /// The names `entitylist` prints for the entity types it knows, padded to 20 columns.
    static let entityTypeNames: [EntityType: String] = [
        .general: "ET_GENERAL", .player: "ET_PLAYER", .item: "ET_ITEM", .missile: "ET_MISSILE", .mover: "ET_MOVER",
        .beam: "ET_BEAM", .portal: "ET_PORTAL", .speaker: "ET_SPEAKER", .pushTrigger: "ET_PUSH_TRIGGER",
        .teleportTrigger: "ET_TELEPORT_TRIGGER", .invisible: "ET_INVISIBLE", .grapple: "ET_GRAPPLE",
    ]

    /// Prints each entity in use after the first, with its type and class (`Svcmd_EntityList_f`, `g_svcmds.c`).
    func listEntities() {
        for number in 1..<max(level.entityCount, 1) where entities[number].isInUse {
            let entity = entities[number]
            print("%3i:", .integer(Int32(number)))
            if let type = EntityType(rawValue: entity.state.entityType), let name = Self.entityTypeNames[type] {
                print("%s", .string(name + String(repeating: " ", count: 20 - name.count)))
            } else {
                print("%3i                 ", .integer(entity.state.entityType))
            }
            if let classname = entity.classname { print("%s", .string(classname)) }
            print("\n")
        }
    }

    /// Returns the client a console command names by number or by name without case, or `nil` after printing
    /// why there is none (`ClientForString`, `g_svcmds.c`).
    ///
    /// Unlike a player's own commands, a client that is still connecting counts.
    ///
    /// - Parameter text: The number or the name.
    /// - Returns: The client's number.
    func clientForConsole(_ text: String) -> Int? {
        if let first = text.gameBytes.first, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(first) {
            let number = QVMLibrary.integer(from: text)
            guard number >= 0, number < Int32(level.maximumClients) else {
                print("Bad client slot: %i\n", .integer(number))
                return nil
            }
            guard clients[Int(number)].persistent.connection != .disconnected else {
                print("Client %i is not connected\n", .integer(number))
                return nil
            }
            return Int(number)
        }
        let wanted = text.lowercasedASCII
        if let number = (0..<level.maximumClients).first(where: {
            clients[$0].persistent.connection != .disconnected
                && clients[$0].persistent.netName.lowercasedASCII == wanted
        }) {
            return number
        }
        print("User %s is not on the server\n", .string(text))
        return nil
    }

    /// Returns a word of the command, cut to a buffer as `trap_Argv` cuts it.
    ///
    /// - Parameters:
    ///   - index: The word's index; 0 is the command.
    ///   - capacity: The buffer's size, its terminating zero included.
    /// - Returns: The word.
    func argument(_ index: Int, capacity: Int) -> String {
        String(gameBytes: services.argument(index).gameBytes.prefix(capacity - 1))
    }

    /// Returns the words of the command from `start` on, joined by spaces (`ConcatArgs`, `g_cmds.c`).
    ///
    /// A word that would fill the line stops it, as in id's loop.
    ///
    /// - Parameter start: The first word's index.
    /// - Returns: The line.
    func concatenatedArguments(from start: Int) -> String {
        var line: [UInt8] = []
        let count = services.argumentCount
        for index in start..<max(count, start) {
            let word = argument(index, capacity: Self.commandCapacity).gameBytes
            if line.count + word.count >= Self.commandCapacity - 1 { break }
            line += word
            if index != count - 1 { line.append(UInt8(ascii: " ")) }
        }
        return String(gameBytes: line)
    }
}
