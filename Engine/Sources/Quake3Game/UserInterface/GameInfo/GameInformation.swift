// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation

/// The arenas and bots the menus offer, read from the scripts at start-up (the globals of `ui_gameinfo.c`).
///
/// ``NativeUserInterface/initialiseGameInformation()`` fills it from `scripts/arenas.txt`, the `.arena` files,
/// `scripts/bots.txt` and the `.bot` files. Each arena gets a `num` key: single-player levels first, in tiers of
/// four, then the special ones (training and final), then the rest. id keeps the infos in a 128 KB pool;
/// ``poolUsed`` counts the same bytes so the same infos are dropped when it is full.
///
/// ```swift
/// let tiers = ui.gameInformation.singlePlayerArenaCount / GameInformation.arenasPerTier
/// ```
struct GameInformation {
    /// The arenas' infos, in the order they were read (`ui_arenaInfos`).
    var arenas: [InfoString] = []

    /// The bots' infos, in the order they were read (`ui_botInfos`).
    var bots: [InfoString] = []

    /// The number of single-player levels, a multiple of four (`ui_numSinglePlayerArenas`).
    var singlePlayerArenaCount: Int32 = 0

    /// The number of special single-player levels: training and the final (`ui_numSpecialSinglePlayerArenas`).
    var specialArenaCount: Int32 = 0

    /// The bytes id's pool has handed out (`allocPoint`).
    var poolUsed = 0

    /// A Boolean value that indicates whether an info didn't fit in the pool (`outOfMemory`).
    var isOutOfMemory = false

    /// The size of id's pool for infos, in bytes (`POOLSIZE`).
    static let poolSize = 128 * 1024

    /// The most arenas (`MAX_ARENAS`, `bg_public.h`).
    static let maximumArenas = 1024

    /// The most bots (`MAX_BOTS`).
    static let maximumBots = 1024

    /// The largest arena or bot file, in bytes, less one (`MAX_ARENAS_TEXT`, `MAX_BOTS_TEXT`).
    static let maximumText = 8192

    /// The number of levels in a single-player tier (`ARENAS_PER_TIER`).
    static let arenasPerTier: Int32 = 4

    /// The last award's number (`AWARD_PERFECT`, `ui_local.h`).
    static let lastAward: Int32 = 5

    /// Returns a place in the pool for `size` bytes, or `nil` when it is full (`UI_Alloc`).
    ///
    /// - Parameter size: The bytes wanted.
    /// - Returns: `true` if they fit; otherwise, `false`, marking the pool as out of memory.
    mutating func allocate(_ size: Int) -> Bool {
        guard poolUsed + size <= Self.poolSize else {
            isOutOfMemory = true
            return false
        }
        poolUsed += (size + 31) & ~31
        return true
    }
}

extension NativeUserInterface {
    /// The colour code of red text (`S_COLOR_RED`).
    static let red = "^1"

    /// The colour code of yellow text (`S_COLOR_YELLOW`).
    static let yellow = "^3"

    /// Reads the arenas and the bots and decides whether this is the demo (`UI_InitGameinfo`).
    ///
    /// - Throws: `EngineError` when a file can't be read.
    mutating func initialiseGameInformation() throws(EngineError) {
        gameInformation = GameInformation()
        try loadArenas()
        try loadBots()
        isDemoVersion =
            services.variableValue("fs_restrict") != 0
            || (gameInformation.specialArenaCount == 0 && gameInformation.singlePlayerArenaCount == 4)
    }

    /// Reads the infos in a script: blocks of keys and values between braces (`UI_ParseInfos`).
    ///
    /// - Parameters:
    ///   - bytes: The script.
    ///   - maximum: The most infos to read.
    /// - Returns: The infos that fit in the pool.
    mutating func parseInfos(_ bytes: [UInt8], maximum: Int) -> [InfoString] {
        var tokenizer = ScriptTokenizer(bytes: bytes)
        var infos: [InfoString] = []
        while true {
            let token = tokenizer.next() ?? ""
            if token.isEmpty { break }
            if token != "{" {
                services.print("Missing { in info file\n")
                break
            }
            if infos.count == maximum {
                services.print("Max infos exceeded\n")
                break
            }
            var info = InfoString()
            while true {
                let key = tokenizer.next() ?? ""
                if key.isEmpty {
                    services.print("Unexpected end of info file\n")
                    break
                }
                if key == "}" { break }
                var value = tokenizer.next(allowingLineBreaks: false) ?? ""
                if value.isEmpty { value = "<NULL>" }
                do { try info.setValue(value, forKey: key) } catch { services.print(error.message) }
            }
            // id keeps room for the arena's number: `\num\` and four digits.
            let size = info.text.unicodeScalars.count + 5 + 4 + 1
            if gameInformation.allocate(size) {
                infos.append(info)
            }
        }
        return infos
    }

    /// Returns a script's bytes, or `nil` after printing why it can't be read (the start of
    /// `UI_LoadArenasFromFile` and `UI_LoadBotsFromFile`).
    ///
    /// - Parameter path: The file's path.
    /// - Returns: The bytes up to the first zero.
    /// - Throws: `EngineError` when the file is damaged.
    func readInfoFile(_ path: String) throws(EngineError) -> [UInt8]? {
        guard let file = try services.openFile(path, mode: .reading) else {
            services.print("\(Self.red)file not found: \(path)\n")
            return nil
        }
        if file.length >= GameInformation.maximumText {
            services.print(
                "\(Self.red)file too large: \(path) is \(file.length), max allowed is \(GameInformation.maximumText)")
            services.closeFile(file.handle)
            return nil
        }
        let bytes = try services.readFile(file.length, from: file.handle)
        services.closeFile(file.handle)
        return Array(bytes.prefix { $0 != 0 })
    }

    /// Returns the files a folder lists with an extension, as `scripts/` paths cut to id's 128-byte buffer
    /// (the loops of `UI_LoadArenas` and `UI_LoadBots`).
    ///
    /// - Parameter fileExtension: The extension, with its dot.
    /// - Returns: The paths.
    func scriptFiles(withExtension fileExtension: String) -> [String] {
        services.listFiles(in: "scripts", extension: fileExtension, capacity: 1024).map { "scripts/" + $0 }
    }

    /// Reads the arenas and numbers them (`UI_LoadArenas`).
    ///
    /// - Throws: `EngineError` when a file is damaged.
    mutating func loadArenas() throws(EngineError) {
        gameInformation.arenas = []
        let arenasFile = try services.registerVariable(
            named: "g_arenasFile", defaultValue: "", flags: [.initialisation, .readOnly])
        let paths = [arenasFile.text.isEmpty ? "scripts/arenas.txt" : arenasFile.text]
        for path in paths + scriptFiles(withExtension: ".arena") {
            guard let bytes = try readInfoFile(path) else { continue }
            let maximum = GameInformation.maximumArenas - gameInformation.arenas.count
            gameInformation.arenas += parseInfos(bytes, maximum: maximum)
        }
        let arenaCount = gameInformation.arenas.count
        services.print("\(arenaCount) arenas parsed\n")
        if gameInformation.isOutOfMemory {
            services.print("\(Self.yellow)WARNING: not anough memory in pool to load all arenas\n")
        }
        for index in gameInformation.arenas.indices {
            setArenaValue(String(index), forKey: "num", at: index)
        }
        var singlePlayer: Int32 = 0
        var special: Int32 = 0
        for arena in gameInformation.arenas {
            let type = arena.value(forKey: "type") ?? ""
            guard !type.isEmpty, type.contains("single") else { continue }
            if !(arena.value(forKey: "special") ?? "").isEmpty {
                special += 1
            } else {
                singlePlayer += 1
            }
        }
        let extra = singlePlayer % GameInformation.arenasPerTier
        if extra != 0 {
            singlePlayer -= extra
            services.print("\(extra) arenas ignored to make count divisible by \(GameInformation.arenasPerTier)\n")
        }
        gameInformation.singlePlayerArenaCount = singlePlayer
        gameInformation.specialArenaCount = special
        var numbers = (singlePlayer: Int32(0), special: singlePlayer, other: singlePlayer + special)
        for index in gameInformation.arenas.indices {
            let arena = gameInformation.arenas[index]
            let type = arena.value(forKey: "type") ?? ""
            let number: Int32
            if !type.isEmpty, type.contains("single") {
                if !(arena.value(forKey: "special") ?? "").isEmpty {
                    number = numbers.special
                    numbers.special += 1
                } else {
                    number = numbers.singlePlayer
                    numbers.singlePlayer += 1
                }
            } else {
                number = numbers.other
                numbers.other += 1
            }
            setArenaValue(String(number), forKey: "num", at: index)
        }
    }

    /// Sets a key of an arena's info, printing why it can't be set (`Info_SetValueForKey`).
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - key: The key.
    ///   - index: The arena's place in ``GameInformation/arenas``.
    private mutating func setArenaValue(_ value: String, forKey key: String, at index: Int) {
        do {
            try gameInformation.arenas[index].setValue(value, forKey: key)
        } catch {
            services.print(error.message)
        }
    }

    /// Reads the bots (`UI_LoadBots`).
    ///
    /// - Throws: `EngineError` when a file is damaged.
    mutating func loadBots() throws(EngineError) {
        gameInformation.bots = []
        let botsFile = try services.registerVariable(
            named: "g_botsFile", defaultValue: "", flags: [.initialisation, .readOnly])
        let paths = [botsFile.text.isEmpty ? "scripts/bots.txt" : botsFile.text]
        for path in paths + scriptFiles(withExtension: ".bot") {
            guard let bytes = try readInfoFile(path) else { continue }
            let maximum = GameInformation.maximumBots - gameInformation.bots.count
            gameInformation.bots += parseInfos(bytes, maximum: maximum)
            if gameInformation.isOutOfMemory {
                services.print("\(Self.yellow)WARNING: not anough memory in pool to load all bots\n")
            }
        }
        services.print("\(gameInformation.bots.count) bots parsed\n")
    }
}
