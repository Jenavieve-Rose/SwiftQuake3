// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Filling in the server options menu and starting the server (`ui_startserver.c`).
///
/// The menu reads and writes its controls through their places in ``ServerOptionsPlaces``; a control the menu
/// lacks reads as id's cleared one: 0, or an empty field.
extension NativeUserInterface {
    /// Returns the value of a server options control, or 0 when the menu doesn't have it.
    ///
    /// - Parameter place: The control's place, or `nil`.
    /// - Returns: Its value.
    func serverOptionsValue(_ place: Int?) -> Int32 {
        guard let place else { return 0 }
        return menus[.serverOptions]?.items[place].value ?? 0
    }

    /// Returns the text of a server options field, or the empty string when the menu doesn't have it.
    ///
    /// - Parameter place: The field's place, or `nil`.
    /// - Returns: Its text.
    func serverOptionsText(_ place: Int?) -> String {
        guard let place else { return "" }
        return menus[.serverOptions]?.items[place].field.text ?? ""
    }

    /// Returns a slot's type: 0 open, 1 bot, 2 closed; always 0 for the first slot, which has no control.
    ///
    /// - Parameter slot: The slot.
    /// - Returns: The type.
    func playerType(_ slot: Int) -> Int32 { serverOptionsValue(serverOptions.places.playerTypes[slot]) }

    /// Sets a slot's type, if it has a control.
    ///
    /// - Parameters:
    ///   - slot: The slot.
    ///   - type: The type: 0 open, 1 bot, 2 closed.
    mutating func setPlayerType(_ slot: Int, to type: Int32) {
        guard let place = serverOptions.places.playerTypes[slot] else { return }
        menus[.serverOptions]?.items[place].value = type
    }

    /// Puts a name in a slot and its text item, cut to 15 bytes.
    ///
    /// - Parameters:
    ///   - slot: The slot.
    ///   - name: The name.
    mutating func setPlayerName(_ slot: Int, to name: String) {
        let kept = String(gameBytes: Array(name.gameBytes.prefix(15)))
        serverOptions.playerNames[slot] = kept
        menus[.serverOptions]?.items[serverOptions.places.playerNames[slot]].text.string = kept
    }

    /// Changes the flags of the server options item at `place`, if the menu has it.
    ///
    /// - Parameters:
    ///   - place: The item's place, or `nil`.
    ///   - flags: The flags.
    ///   - isSet: Whether to set them rather than clear them.
    mutating func setServerOptionsFlags(_ place: Int?, _ flags: MenuItemFlags, _ isSet: Bool) {
        guard let place else { return }
        if isSet {
            menus[.serverOptions]?.items[place].flags.formUnion(flags)
        } else {
            menus[.serverOptions]?.items[place].flags.subtract(flags)
        }
    }

    /// Fills the limits from the game type's variables, the host name, purity, the level shot and the map's
    /// name, then the slots (`ServerOptions_SetMenuItems`, `ui_startserver.c`).
    mutating func setServerOptionsItems() {
        func limit(_ name: String, _ maximum: Float) -> String {
            formatted(
                capacity: 4, "%i", .integer(Int32(truncating: min(max(services.variableValue(name), 0), maximum))))
        }
        let places = serverOptions.places
        var fields: [(Int?, String)] = []
        switch GameType(rawValue: serverOptions.gameType) {
        case .tournament:
            fields = [
                (places.fragLimit, limit("ui_tourney_fraglimit", 999)),
                (places.timeLimit, limit("ui_tourney_timelimit", 999)),
            ]
        case .team:
            fields = [
                (places.fragLimit, limit("ui_team_fraglimit", 999)),
                (places.timeLimit, limit("ui_team_timelimit", 999)),
            ]
            setServerOptionsValue(
                places.friendlyFire, Int32(truncating: min(max(services.variableValue("ui_team_friendly"), 0), 1)))
        case .captureTheFlag:
            fields = [
                (places.flagLimit, limit("ui_ctf_capturelimit", 100)),
                (places.timeLimit, limit("ui_ctf_timelimit", 999)),
            ]
            setServerOptionsValue(
                places.friendlyFire, Int32(truncating: min(max(services.variableValue("ui_ctf_friendly"), 0), 1)))
        default:
            fields = [
                (places.fragLimit, limit("ui_ffa_fraglimit", 999)), (places.timeLimit, limit("ui_ffa_timelimit", 999)),
            ]
        }
        for (place, text) in fields {
            if let place { menus[.serverOptions]?.items[place].field.text = text }
        }
        serverOptions.hostName = String(gameBytes: Array(variableText("sv_hostname").gameBytes.prefix(255)))
        if let place = places.hostName { menus[.serverOptions]?.items[place].field.text = serverOptions.hostName }
        setServerOptionsValue(places.pure, Int32(truncating: min(max(services.variableValue("sv_pure"), 0), 1)))
        let map =
            startServer.maps.indices.contains(Int(startServer.currentMap))
            ? startServer.maps[Int(startServer.currentMap)] : ""
        let picture = formatted(capacity: 64, "levelshots/%s", .string(map))
        menus[.serverOptions]?.items[1].name = picture
        let shown = menus[.startServer]?.items[Self.startServerMapNameIndex].text.string ?? ""
        serverOptions.mapName = String(gameBytes: shown.gameBytes.map(\.uppercasedASCII))
        initialisePlayerSlots()
        setPlayerSlots()
        initialiseBotNames()
        setPlayerSlots()
    }

    /// Sets the value of a server options control, if the menu has it.
    ///
    /// - Parameters:
    ///   - place: The control's place, or `nil`.
    ///   - value: The value.
    private mutating func setServerOptionsValue(_ place: Int?, _ value: Int32) {
        guard let place else { return }
        menus[.serverOptions]?.items[place].value = value
    }

    /// Opens every slot for multiplayer, closing those past 8 outside team games, or makes every slot a bot
    /// for single player; gives the first slot to the human unless the server is dedicated; and splits the
    /// teams into blue and red halves (`ServerOptions_InitPlayerItems`, `ui_startserver.c`).
    private mutating func initialisePlayerSlots() {
        let places = serverOptions.places
        for slot in 0..<Self.playerSlots { setPlayerType(slot, to: serverOptions.isMultiplayer ? 0 : 1) }
        if serverOptions.isMultiplayer, serverOptions.gameType < GameType.team.rawValue {
            for slot in 8..<Self.playerSlots { setPlayerType(slot, to: 2) }
        }
        if serverOptionsValue(places.dedicated) == 0 {
            let name = String(gameBytes: Array(services.variableText("name").gameBytes.prefix(15)))
            setPlayerName(0, to: name.withoutColourCodes)
        }
        guard serverOptions.gameType >= GameType.team.rawValue else { return }
        for slot in 0..<Self.playerSlots {
            setServerOptionsValue(places.playerTeams[slot], slot < Self.playerSlots / 2 ? 0 : 1)
        }
    }

    /// Shows the names of the bot slots and hides the others, shows the teams of slots not closed, and
    /// labels the first slot `Human` or `Open` (`ServerOptions_SetPlayerItems`, `ui_startserver.c`).
    mutating func setPlayerSlots() {
        let places = serverOptions.places
        let start: Int
        if serverOptionsValue(places.dedicated) == 0 {
            menus[.serverOptions]?.items[places.player0].text.string = "Human"
            setServerOptionsFlags(places.playerNames[0], .hidden, false)
            start = 1
        } else {
            menus[.serverOptions]?.items[places.player0].text.string = "Open"
            start = 0
        }
        for slot in start..<Self.playerSlots {
            setServerOptionsFlags(places.playerNames[slot], [.inactive, .hidden], playerType(slot) != 1)
        }
        guard serverOptions.gameType >= GameType.team.rawValue else { return }
        for slot in start..<Self.playerSlots {
            setServerOptionsFlags(places.playerTeams[slot], [.inactive, .hidden], playerType(slot) == 2)
        }
    }

    /// Fills the bot slots: a fixed line-up in team games, otherwise the map's own bots from its arena's
    /// `bots` key, with the remaining slots open up to the eighth and closed after
    /// (`ServerOptions_InitBotNames`, `ui_startserver.c`).
    ///
    /// A name the bot files don't know leaves its slot's name empty.
    private mutating func initialiseBotNames() {
        if serverOptions.gameType >= GameType.team.rawValue {
            let isTeam = serverOptions.gameType == GameType.team.rawValue
            for (slot, name) in [(1, "grunt"), (2, "major"), (6, "sarge"), (7, "grunt"), (8, "major")] {
                setPlayerName(slot, to: name)
            }
            for slot in [3, 9] {
                if isTeam { setPlayerName(slot, to: "visor") } else { setPlayerType(slot, to: 2) }
            }
            for slot in [4, 5, 10, 11] { setPlayerType(slot, to: 2) }
            return
        }
        var count = 1
        let arena = arenaInformation(map: serverOptions.mapName)
        var bots = Array((arena?.value(forKey: "bots") ?? "").gameBytes.prefix(1023))
        bots.append(0)
        var index = 0
        while bots[index] != 0, count < Self.playerSlots {
            while bots[index] == UInt8(ascii: " ") { index += 1 }
            let start = index
            while bots[index] != 0, bots[index] != UInt8(ascii: " ") { index += 1 }
            let bot = String(gameBytes: Array(bots[start..<index]))
            if bots[index] != 0 { index += 1 }
            setPlayerName(count, to: botInformation(name: bot)?.value(forKey: "name") ?? "")
            count += 1
        }
        for slot in count..<Self.playerSlots { setPlayerName(slot, to: "--------") }
        while count < 8 {
            setPlayerType(count, to: 0)
            count += 1
        }
        for slot in count..<Self.playerSlots where playerType(slot) == 1 { setPlayerType(slot, to: 2) }
    }

    /// Returns `true` if a bot is already in another bot slot, on the same team as the slot being filled in
    /// team games; otherwise, `false` (`BotAlreadySelected`, `ui_startserver.c`).
    ///
    /// - Parameter name: The bot's name.
    /// - Returns: Whether it is taken.
    func isBotSelected(_ name: String) -> Bool {
        let places = serverOptions.places
        let team = serverOptionsValue(places.playerTeams[Int(serverOptions.newBotIndex)])
        for slot in 1..<Self.playerSlots where playerType(slot) == 1 {
            if serverOptions.gameType >= GameType.team.rawValue, serverOptionsValue(places.playerTeams[slot]) != team {
                continue
            }
            if name.matchesIgnoringCase(serverOptions.playerNames[slot]) { return true }
        }
        return false
    }

    /// Stores the limits in the game type's variables, sets the server's variables, and queues the map, the
    /// bots and the human's team (`ServerOptions_Start`, `ui_startserver.c`).
    ///
    /// The maximum clients counts the slots that are open, or bots with a name. Bots whose name is empty or
    /// starts with `-` aren't added.
    ///
    /// - Throws: `EngineError` when a variable or a command fails.
    func startServerFromOptions() throws(EngineError) {
        let places = serverOptions.places
        let timeLimit = serverOptionsText(places.timeLimit).bytecodeInteger
        let fragLimit = serverOptionsText(places.fragLimit).bytecodeInteger
        let flagLimit = serverOptionsText(places.flagLimit).bytecodeInteger
        let dedicated = serverOptionsValue(places.dedicated)
        let friendlyFire = serverOptionsValue(places.friendlyFire)
        let skill = serverOptionsValue(places.botSkill) + 1
        let names = serverOptions.playerNames
        let clients = (0..<Self.playerSlots).filter {
            playerType($0) != 2 && !(playerType($0) == 1 && names[$0].isEmpty)
        }
        let prefixes: [GameType: (String, Bool)] = [
            .tournament: ("ui_tourney", false), .team: ("ui_team", true), .captureTheFlag: ("ui_ctf", true),
        ]
        let (prefix, setsFriendly) =
            prefixes[GameType(rawValue: serverOptions.gameType) ?? .freeForAll] ?? ("ui_ffa", false)
        try services.setVariableValue("\(prefix)_fraglimit", to: Float(fragLimit))
        try services.setVariableValue("\(prefix)_timelimit", to: Float(timeLimit))
        if setsFriendly { try services.setVariableValue("\(prefix)_friendlt", to: Float(friendlyFire)) }
        try services.setVariableValue("sv_maxclients", to: Float(min(clients.count, 12)))
        try services.setVariableValue("dedicated", to: Float(min(max(dedicated, 0), 2)))
        try services.setVariableValue("timelimit", to: Float(max(timeLimit, 0)))
        try services.setVariableValue("fraglimit", to: Float(max(fragLimit, 0)))
        try services.setVariableValue("capturelimit", to: Float(max(flagLimit, 0)))
        try services.setVariableValue("g_friendlyfire", to: Float(friendlyFire))
        try services.setVariableValue("sv_pure", to: Float(serverOptionsValue(places.pure)))
        let hostName = places.hostName == nil ? serverOptions.hostName : serverOptionsText(places.hostName)
        try services.setVariable("sv_hostname", to: hostName)
        try services.setVariableValue("sv_punkbuster", to: Float(serverOptionsValue(places.punkBuster)))
        let map =
            startServer.maps.indices.contains(Int(startServer.currentMap))
            ? startServer.maps[Int(startServer.currentMap)] : ""
        try services.executeText("wait ; wait ; map \(map)\n", timing: .append)
        try services.executeText("wait 3\n", timing: .append)
        let isTeam = serverOptions.gameType >= GameType.team.rawValue
        let teams = ["Blue", "Red"]
        for slot in 1..<Self.playerSlots where playerType(slot) == 1 {
            guard let first = names[slot].gameBytes.first, first != UInt8(ascii: "-") else { continue }
            let team = teams[Int(min(max(serverOptionsValue(places.playerTeams[slot]), 0), 1))]
            let command =
                isTeam
                ? formatted(capacity: 64, "addbot %s %i %s\n", .string(names[slot]), .integer(skill), .string(team))
                : formatted(capacity: 64, "addbot %s %i\n", .string(names[slot]), .integer(skill))
            try services.executeText(command, timing: .append)
        }
        if dedicated == 0, isTeam {
            let team = teams[Int(min(max(serverOptionsValue(places.playerTeams[0]), 0), 1))]
            try services.executeText("wait 5; team \(team)\n", timing: .append)
        }
    }
}
