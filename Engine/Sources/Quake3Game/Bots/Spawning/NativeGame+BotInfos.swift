// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_bot.c (`G_ParseInfos`, `G_LoadArenasFromFile`, `G_LoadArenas`, `G_GetArenaInfoByMap`,
// `G_LoadBotsFromFile`, `G_LoadBots`, `G_GetBotInfoByNumber`, `G_GetBotInfoByName`)

import Quake3Commands
import Quake3FileSystem
import Quake3Foundation

extension NativeGame {
    /// Reads the infos in a script: blocks of keys and values between braces (`G_ParseInfos`).
    ///
    /// Each info takes its length and room for an arena's number (`\num\` and four digits) from the module's
    /// pool, as id's `G_Alloc` does.
    ///
    /// - Parameters:
    ///   - bytes: The script.
    ///   - maximum: The most infos to read.
    /// - Returns: The infos.
    /// - Throws: `EngineError.drop` when the pool runs out.
    mutating func parseGameInfos(_ bytes: [UInt8], maximum: Int) throws(EngineError) -> [InfoString] {
        var tokenizer = ScriptTokenizer(bytes: bytes)
        var infos: [InfoString] = []
        while true {
            let token = tokenizer.next() ?? ""
            if token.isEmpty { break }
            if token != "{" {
                print("Missing { in info file\n")
                break
            }
            if infos.count == maximum {
                print("Max infos exceeded\n")
                break
            }
            var info = InfoString()
            while true {
                let key = tokenizer.next() ?? ""
                if key.isEmpty {
                    print("Unexpected end of info file\n")
                    break
                }
                if key == "}" { break }
                var value = tokenizer.next(allowingLineBreaks: false) ?? ""
                if value.isEmpty { value = "<NULL>" }
                do { try info.setValue(value, forKey: key) } catch { print("%s", .string(error.message)) }
            }
            try allocate(info.text.gameBytes.count + 5 + 4 + 1)
            infos.append(info)
        }
        return infos
    }

    /// Returns a script's bytes, or `nil` after printing why it can't be read (the start of
    /// `G_LoadArenasFromFile` and `G_LoadBotsFromFile`).
    ///
    /// - Parameter path: The file's path.
    /// - Returns: The bytes up to the first zero.
    /// - Throws: `EngineError` when the file is damaged.
    private func readGameInfoFile(_ path: String) throws(EngineError) -> [UInt8]? {
        guard let file = try services.openFile(path, mode: .reading) else {
            services.print("^1file not found: \(path)\n")
            return nil
        }
        let capacity = BotAIState.botsTextCapacity
        if file.length >= capacity {
            services.print("^1file too large: \(path) is \(file.length), max allowed is \(capacity)")
            services.closeFile(file.handle)
            return nil
        }
        let bytes = try services.readFile(file.length, from: file.handle)
        services.closeFile(file.handle)
        return Array(bytes.prefix { $0 != 0 })
    }

    /// Returns the `scripts/` files with an extension, as many as id's 1,024-byte list holds.
    ///
    /// - Parameter fileExtension: The extension, with its dot.
    /// - Returns: The paths.
    private func gameScriptFiles(withExtension fileExtension: String) -> [String] {
        services.listFiles(in: "scripts", extension: fileExtension, capacity: 1024).map { "scripts/" + $0 }
    }

    /// Reads the arenas of `g_arenasFile` or `scripts/arenas.txt` and the `.arena` scripts, and numbers them
    /// (`G_LoadArenas`).
    ///
    /// - Throws: `EngineError` when a file is damaged or the pool runs out.
    mutating func loadArenaInfos() throws(EngineError) {
        bots.arenaInfos = []
        let arenasFile = try services.registerVariable(
            named: "g_arenasFile", defaultValue: "", flags: [.initialisation, .readOnly])
        let first = arenasFile.text.isEmpty ? "scripts/arenas.txt" : arenasFile.text
        for path in [first] + gameScriptFiles(withExtension: ".arena") {
            guard let bytes = try readGameInfoFile(path) else { continue }
            bots.arenaInfos += try parseGameInfos(bytes, maximum: BotAIState.arenaCapacity - bots.arenaInfos.count)
        }
        services.print("\(bots.arenaInfos.count) arenas parsed\n")
        for index in bots.arenaInfos.indices {
            do { try bots.arenaInfos[index].setValue(String(index), forKey: "num") } catch {
                print("%s", .string(error.message))
            }
        }
    }

    /// Returns the arena whose `map` key names a map, ignoring case (`G_GetArenaInfoByMap`).
    ///
    /// - Parameter map: The map's name.
    /// - Returns: The arena's info, or `nil` for none.
    func arenaInformation(forMap map: String) -> InfoString? {
        bots.arenaInfos.first { ($0.value(forKey: "map") ?? "").matchesIgnoringCase(map) }
    }

    /// Reads the bots of `g_botsFile` or `scripts/bots.txt` and the `.bot` scripts, when bots are on
    /// (`G_LoadBots`).
    ///
    /// - Throws: `EngineError` when a file is damaged or the pool runs out.
    mutating func loadBotInfos() throws(EngineError) {
        guard services.variableInteger("bot_enable") != 0 else { return }
        bots.botInfos = []
        let botsFile = try services.registerVariable(
            named: "g_botsFile", defaultValue: "", flags: [.initialisation, .readOnly])
        let first = botsFile.text.isEmpty ? "scripts/bots.txt" : botsFile.text
        for path in [first] + gameScriptFiles(withExtension: ".bot") {
            guard let bytes = try readGameInfoFile(path) else { continue }
            bots.botInfos += try parseGameInfos(bytes, maximum: BotAIState.botCapacity - bots.botInfos.count)
        }
        services.print("\(bots.botInfos.count) bots parsed\n")
    }

    /// Returns a bot's info by its place in the list, printing an error for a bad number
    /// (`G_GetBotInfoByNumber`).
    ///
    /// - Parameter number: The bot's place.
    /// - Returns: The info, or `nil` for a number out of range.
    func botInformation(number: Int) -> InfoString? {
        guard bots.botInfos.indices.contains(number) else {
            services.print("^1Invalid bot number: \(number)\n")
            return nil
        }
        return bots.botInfos[number]
    }

    /// Returns the bot whose `name` key matches a name, ignoring case (`G_GetBotInfoByName`).
    ///
    /// - Parameter name: The bot's name.
    /// - Returns: The info, or `nil` for none.
    func botInformation(named name: String) -> InfoString? {
        bots.botInfos.first { ($0.value(forKey: "name") ?? "").matchesIgnoringCase(name) }
    }
}
