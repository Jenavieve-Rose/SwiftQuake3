// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The single-player results' buttons, as their `id`s in `ui_sppostgame.c`.
///
/// ```swift
/// let control = PostgameMenuItem(rawValue: 11)  // .next
/// ```
enum PostgameMenuItem: Int32 {
    /// Replay, which restarts the level (`ID_AGAIN`).
    case again = 10

    /// Next, which starts the next level (`ID_NEXT`).
    case next = 11

    /// Menu, which goes back to the level menu (`ID_MENU`).
    case menu = 12
}

extension NativeUserInterface {
    /// The configuration string of the server's system info (`CS_SYSTEMINFO`).
    static let systemInformationString: Int32 = 1

    /// The medals' names, by kind (`ui_medalNames`, `ui_sppostgame.c`).
    static let medalNames = ["Accuracy", "Impressive", "Excellent", "Gauntlet", "Frags", "Perfect"]

    /// Opens the results of a single-player level from the `postgame` command the game sends, after saving
    /// the finish and the medals earned (`UI_SPPostgameMenu_f`, `ui_sppostgame.c`).
    ///
    /// The command's arguments are the number of players, the player's client number, the six medals' counts
    /// (accuracy, impressive, excellent, gauntlet, frags, perfect), then each player's client number, rank and
    /// score. Nothing opens for a map that is no arena's.
    ///
    /// ```swift
    /// case "postgame": try singlePlayerPostgameMenuCommand()
    /// ```
    ///
    /// - Throws: `EngineError` when a variable, a sound, a command or the menu fails.
    mutating func singlePlayerPostgameMenuCommand() throws(EngineError) {
        postgame = PostgameState()
        postgame.serverIdentifier = serverIdentifier()
        let map = NativeGame.value(of: "mapname", in: information(Self.serverInformationString))
        guard let arena = arenaInformation(map: String(gameBytes: Array(map.gameBytes.prefix(63)))) else { return }
        postgame.level = (arena.value(forKey: "num") ?? "").bytecodeInteger
        func argument(_ index: Int) -> Int32 { services.argument(index).bytecodeInteger }
        postgame.clientCount = min(argument(1), 8)
        let playerNumber = argument(2)
        var playerRank: Int32 = 8
        for slot in 0..<Int(max(postgame.clientCount, 0)) {
            postgame.clientNumbers[slot] = argument(8 + slot * 3 + 1)
            postgame.ranks[slot] = argument(8 + slot * 3 + 2)
            postgame.scores[slot] = argument(8 + slot * 3 + 3)
            if postgame.clientNumbers[slot] == playerNumber {
                playerRank = (postgame.ranks[slot] & ~NativeGame.rankTiedFlag) + 1
            }
        }
        try setBestScore(level: postgame.level, score: playerRank)
        try earnMedals((3...8).map { argument($0) })
        postgame.won = playerRank == 1 ? tierCompleted(levelWon: postgame.level) : -1
        postgame.startTime = realTime
        postgame.scoreboardTime = realTime
        services.keyCatchers = Self.userInterfaceCatcher
        stack = []
        menus[.singlePlayerPostgame] = MenuFramework(draw: .postgame, key: .postgame, wrapsAround: true)
        postgame.ignoreKeysTime = realTime + 1500
        try cacheSinglePlayerPostgameMenu()
        for (control, art, x, flag) in [
            (PostgameMenuItem.menu, "menu", Int32(0), MenuItemFlags.leftJustify),
            (.again, "replay", 320, .centreJustify), (.next, "next", 640, .rightJustify),
        ] {
            var item = MenuItem(type: .bitmap, name: "menu/art/\(art)_0", x: x, y: 480 - 64)
            item.flags = [flag, .pulseIfFocus, .inactive]
            item.callback = .postgame
            item.identifier = control.rawValue
            item.bitmap.width = 128
            item.bitmap.height = 64
            item.bitmap.focusPicture = "menu/art/\(art)_1"
            try addItem(item, to: .singlePlayerPostgame)
        }
        try pushMenu(.singlePlayerPostgame)
        try setCursor(of: .singlePlayerPostgame, to: playerRank == 1 ? 2 : 1)
        for place in 0..<3 { preparePlaceName(place) }
        if playerRank != 1 {
            postgame.winnerSound = try services.registerSound(
                "sound/player/announce/\(postgame.placeNames[0])_wins.wav", isCompressed: false)
            try services.executeText("music music/loss\n", timing: .append)
        } else {
            postgame.winnerSound = try services.registerSound(
                "sound/player/announce/youwin.wav", isCompressed: false)
            try services.executeText("music music/win\n", timing: .append)
        }
        postgame.phase = 1
        postgame.lastTier = singlePlayerTierCount + (specialArenaInformation("final") != nil ? 1 : 0)
    }

    /// Returns the server's `sv_serverid`, which changes with each level.
    ///
    /// - Returns: The number.
    func serverIdentifier() -> Int32 {
        NativeGame.value(of: "sv_serverid", in: information(Self.systemInformationString)).bytecodeInteger
    }

    /// Saves the medals of a level and lists those earned: accuracy of 50 or more, any impressive, excellent
    /// or gauntlet, each new hundred frags, and a perfect.
    ///
    /// - Parameter values: The six counts the game sent, by kind.
    /// - Throws: `EngineError` when the medals' variable can't be set.
    private mutating func earnMedals(_ values: [Int32]) throws(EngineError) {
        func earn(_ award: Int, _ level: Int32) {
            postgame.awardsEarned[Int(postgame.awardCount)] = Int32(award)
            postgame.awardLevels[Int(postgame.awardCount)] = level
            postgame.awardCount += 1
        }
        if values[0] >= 50 {
            try logAward(0, data: 1)
            earn(0, values[0])
        }
        for award in 1...3 where values[award] != 0 {
            try logAward(Int32(award), data: values[award])
            earn(award, values[award])
        }
        let oldFrags = awardLevel(4) / 100
        try logAward(4, data: values[4])
        let newFrags = awardLevel(4) / 100
        if newFrags > oldFrags { earn(4, newFrags * 100) }
        if values[5] != 0 {
            try logAward(5, data: 1)
            earn(5, 1)
        }
    }

    /// Puts a podium place's player name, without colours, shortened until it fits 256 units (`Prepname`,
    /// `ui_sppostgame.c`).
    ///
    /// - Parameter place: The place, 0 to 2.
    private mutating func preparePlaceName(_ place: Int) {
        let player = information(Self.playersString + postgame.clientNumbers[place])
        var name = String(gameBytes: Array(NativeGame.value(of: "n", in: player).gameBytes.prefix(63)))
            .withoutColourCodes.gameBytes
        while !name.isEmpty, NativeClientGame.proportionalWidth(String(gameBytes: name)) > 256 {
            name.removeLast()
        }
        postgame.placeNames[place] = String(gameBytes: name)
    }

    /// Restarts the level, starts the next one, or goes back to the level menu (the events of
    /// `ui_sppostgame.c`).
    ///
    /// Next plays the level after the one won, or the first level after training; a level in a tier not yet
    /// open, or past the tiers, gives way to the first level not won.
    ///
    /// - Parameters:
    ///   - identifier: The button's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when the menu or a command fails.
    mutating func postgameEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated, let control = PostgameMenuItem(rawValue: identifier) else { return }
        try popMenu()
        switch control {
        case .again: try services.executeText("map_restart 0\n", timing: .append)
        case .menu: try services.executeText("disconnect; levelselect\n", timing: .append)
        case .next:
            let perTier = GameInformation.arenasPerTier
            var level = postgame.won == 0 ? 0 : postgame.level + 1
            let levelSet = level / perTier
            var currentLevel = currentGame()
            if currentLevel == -1 { currentLevel = postgame.level }
            if levelSet > currentLevel / perTier || levelSet == singlePlayerTierCount { level = currentLevel }
            guard let arena = arenaInformation(number: level) else { return }
            try startSinglePlayerArena(arena)
        }
    }

    /// Skips the podium on any key, then the medals, after which keys go to the buttons; Escape and the right
    /// mouse button do nothing (`UI_SPPostgameMenu_MenuKey`, `ui_sppostgame.c`).
    ///
    /// Keys are ignored for 1.5 seconds after the results open and a quarter of a second after each skip.
    ///
    /// - Parameter key: The key's number.
    /// - Returns: The sound to play.
    /// - Throws: `EngineError` when the command or the key's work fails.
    mutating func postgameKey(_ key: Int32) throws(EngineError) -> Int32 {
        guard realTime >= postgame.ignoreKeysTime else { return 0 }
        if postgame.phase == 1 || postgame.phase == 2 {
            if postgame.phase == 1 { try services.executeText("abort_podium\n", timing: .append) }
            postgame.phase += 1
            postgame.startTime = realTime
            postgame.ignoreKeysTime = realTime + 250
            return 0
        }
        if key == KeyNumber.escape || key == KeyNumber.mouse2 { return 0 }
        return try defaultKey(.singlePlayerPostgame, key: key)
    }
}
