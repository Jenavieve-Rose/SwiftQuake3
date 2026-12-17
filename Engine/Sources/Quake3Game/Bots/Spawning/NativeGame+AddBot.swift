// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_bot.c (`G_AddBot`, `Svcmd_AddBot_f`, `Svcmd_BotList_f`, `G_BotConnect`)

import Quake3Foundation

extension NativeGame {
    /// Adds a bot from `scripts/bots.txt` as a client: its user information, a free slot, its connection, and its
    /// entry now or after a delay (`G_AddBot`).
    ///
    /// The bot's skill sets its handicap below 4; a bot without a team joins the smaller team in a team game, and
    /// red otherwise.
    ///
    /// ```swift
    /// try addBot(named: "sarge", skill: 4, team: "", delay: 0, alternativeName: "")
    /// ```
    ///
    /// - Parameters:
    ///   - name: The bot's `name` in its info.
    ///   - skill: The skill, from 1 to 5.
    ///   - team: The team's name, or empty to choose.
    ///   - delay: The milliseconds before the bot enters, 0 for now.
    ///   - alternativeName: A name to play under, or empty for the bot's `funname` or `name`.
    /// - Throws: `EngineError` when the engine or the bot AI fails.
    mutating func addBot(named name: String, skill: Float, team: String, delay: Int32, alternativeName: String)
        throws(EngineError)
    {
        guard let botInformation = botInformation(named: name) else {
            print("^1Error: Bot '%s' not defined\n", .string(name))
            return
        }
        let value = { (key: String) -> String in botInformation.value(forKey: key) ?? "" }
        var information = InfoString()
        var botName = value("funname")
        if botName.isEmpty { botName = value("name") }
        if !alternativeName.isEmpty { botName = alternativeName }
        setInformation(&information, "name", botName)
        setInformation(&information, "rate", "25000")
        setInformation(&information, "snaps", "20")
        setInformation(&information, "skill", QVMFormat.format("%1.2f", .float(skill)))
        if skill >= 1 && skill < 2 {
            setInformation(&information, "handicap", "50")
        } else if skill >= 2 && skill < 3 {
            setInformation(&information, "handicap", "70")
        } else if skill >= 3 && skill < 4 {
            setInformation(&information, "handicap", "90")
        }
        let model = value("model").isEmpty ? "visor/default" : value("model")
        setInformation(&information, "model", model)
        setInformation(&information, "team_model", model)
        let headModel = value("headmodel").isEmpty ? model : value("headmodel")
        setInformation(&information, "headmodel", headModel)
        setInformation(&information, "team_headmodel", headModel)
        setInformation(&information, "sex", value("gender").isEmpty ? "male" : value("gender"))
        setInformation(&information, "color1", value("color1").isEmpty ? "4" : value("color1"))
        setInformation(&information, "color2", value("color2").isEmpty ? "5" : value("color2"))
        guard !value("aifile").isEmpty else {
            services.print("^1Error: bot has no aifile specified\n")
            return
        }
        guard let client = allocateBotClient() else {
            print("^1Unable to add bot.  All player slots are in use.\n")
            print("^1Start server with more 'open' slots (or check setting of sv_maxclients cvar).\n")
            return
        }
        var team = team
        if team.isEmpty {
            let isTeamGame = variable(.gameType).integer >= GameType.team.rawValue
            team = !isTeamGame || pickTeam(ignoring: client) == .red ? "red" : "blue"
        }
        setInformation(&information, "characterfile", value("aifile"))
        setInformation(&information, "skill", QVMFormat.format("%5.2f", .float(skill)))
        setInformation(&information, "team", team)
        entities[client].shared.serverFlags.insert(.bot)
        entities[client].isInUse = true
        try services.setUserInfo(information.text, of: client)
        if try connectClient(client, isFirstTime: true, isBot: true) != nil { return }
        if delay == 0 {
            try beginClient(client)
            return
        }
        try addBotToSpawnQueue(client, delay: delay)
    }

    /// Sets a key of an info string, printing why it can't be set (`Info_SetValueForKey`).
    ///
    /// - Parameters:
    ///   - information: The info string.
    ///   - key: The key.
    ///   - value: The value.
    func setInformation(_ information: inout InfoString, _ key: String, _ value: String) {
        do { try information.setValue(value, forKey: key) } catch { print("%s", .string(error.message)) }
    }

    /// Runs `addbot <name> [skill] [team] [delay] [altname]` when bots are on (`Svcmd_AddBot_f`).
    ///
    /// A bot added more than a second into a level of a game with a client asks the client to load its media
    /// (`loaddefered`).
    ///
    /// - Throws: `EngineError` when the engine or the bot AI fails.
    mutating func runAddBotCommand() throws(EngineError) {
        guard services.variableInteger("bot_enable") != 0 else { return }
        let name = argument(1, capacity: Self.tokenCapacity)
        guard !name.isEmpty else {
            services.print("Usage: Addbot <botname> [skill 1-5] [team] [msec delay] [altname]\n")
            return
        }
        let skillText = argument(2, capacity: Self.tokenCapacity)
        let skill = skillText.isEmpty ? 4 : QVMLibrary.float(from: skillText)
        let team = argument(3, capacity: Self.tokenCapacity)
        let delayText = argument(4, capacity: Self.tokenCapacity)
        let delay = delayText.isEmpty ? 0 : QVMLibrary.integer(from: delayText)
        let alternativeName = argument(5, capacity: Self.tokenCapacity)
        try addBot(named: name, skill: skill, team: team, delay: delay, alternativeName: alternativeName)
        if level.time &- level.startTime > 1000 && services.variableInteger("cl_running") != 0 {
            try services.sendServerCommand("loaddefered\n", to: nil, in: &self)
        }
    }

    /// Prints the bots: name, model, AI file and fun name (`Svcmd_BotList_f`).
    func listBots() {
        services.print("^1name             model            aifile              funname\n")
        for information in bots.botInfos {
            let value = { (key: String, fallback: String) -> String in
                let text = information.value(forKey: key) ?? ""
                return text.isEmpty ? fallback : text
            }
            services.print(
                QVMFormat.format(
                    "%-16s %-16s %-20s %-20s\n", .string(value("name", "UnnamedPlayer")),
                    .string(value("model", "visor/default")), .string(value("aifile", "bots/default_c.c")),
                    .string(value("funname", ""))))
        }
    }

    /// Sets a connecting bot's AI up from its user information, dropping it when that fails, and returns whether
    /// it worked (`G_BotConnect`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - isRestart: Whether the bot is kept over a restart.
    /// - Returns: `true` if the bot's AI is set up; otherwise, `false`.
    /// - Throws: `EngineError` when the engine or the bot AI fails.
    mutating func connectBot(_ client: Int, isRestart: Bool) throws(EngineError) -> Bool {
        let information = try services.userInfo(of: client)
        let capacity = BotSettings.pathCapacity - 1
        var settings = BotSettings()
        settings.characterFile = String(
            gameBytes: Self.value(of: "characterfile", in: information).gameBytes.prefix(capacity))
        settings.skill = QVMLibrary.float(from: Self.value(of: "skill", in: information))
        settings.team = String(gameBytes: Self.value(of: "team", in: information).gameBytes.prefix(capacity))
        guard try setUpBotClient(client, settings: settings, isRestart: isRestart) else {
            try services.dropClient(client, reason: "BotAISetupClient failed", in: &self)
            return false
        }
        return true
    }
}
