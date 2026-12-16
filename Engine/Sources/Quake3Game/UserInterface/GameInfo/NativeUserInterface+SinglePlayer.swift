// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Finding arenas and bots, and the single-player scores, medals and films (`ui_gameinfo.c`).
///
/// The scores live in the archived variables `g_spScores1` to `g_spScores5`, one per skill, as info strings
/// whose keys are `l` and a level's number and whose values are the best finish, 1 to 8. The medals live in
/// `g_spAwards` (`a` and an award's number) and the films already shown in `g_spVideos` (`tier` and a number).
extension NativeUserInterface {
    /// Returns a variable's value as an info string, cut as id's `MAX_INFO_VALUE` buffer cuts it.
    ///
    /// - Parameter name: The variable's name.
    /// - Returns: The info string; empty when the text can't be one.
    func infoVariable(_ name: String) -> InfoString {
        (try? InfoString(variableText(name))) ?? InfoString()
    }

    /// Sets a key of an info string, printing why it can't be set (`Info_SetValueForKey`).
    ///
    /// - Parameters:
    ///   - info: The info string.
    ///   - value: The value.
    ///   - key: The key.
    func setInfoValue(_ info: inout InfoString, _ value: String, forKey key: String) {
        do { try info.setValue(value, forKey: key) } catch { services.print(error.message) }
    }

    /// Returns the info of the arena with a number, or `nil` (`UI_GetArenaInfoByNumber`).
    ///
    /// - Parameter number: The arena's `num`.
    /// - Returns: The info; `nil`, after a warning, for a number out of range.
    func arenaInformation(number: Int32) -> InfoString? {
        guard number >= 0, number < Int32(gameInformation.arenas.count) else {
            services.print("\(Self.red)Invalid arena number: \(number)\n")
            return nil
        }
        return gameInformation.arenas.first {
            let value = $0.value(forKey: "num") ?? ""
            return !value.isEmpty && value.bytecodeInteger == number
        }
    }

    /// Returns the info of the arena of a map, the name in any case, or `nil` (`UI_GetArenaInfoByMap`).
    ///
    /// - Parameter map: The map's name.
    /// - Returns: The info.
    func arenaInformation(map: String) -> InfoString? {
        gameInformation.arenas.first { ($0.value(forKey: "map") ?? "").matchesIgnoringCase(map) }
    }

    /// Returns the info of the special arena with a tag, such as `training` or `final`, or `nil`
    /// (`UI_GetSpecialArenaInfo`).
    ///
    /// - Parameter tag: The `special` key's value, in any case.
    /// - Returns: The info.
    func specialArenaInformation(_ tag: String) -> InfoString? {
        gameInformation.arenas.first { ($0.value(forKey: "special") ?? "").matchesIgnoringCase(tag) }
    }

    /// Returns the info of the bot with a number, or `nil` (`UI_GetBotInfoByNumber`).
    ///
    /// - Parameter number: The bot's place in the list.
    /// - Returns: The info; `nil`, after a warning, for a number out of range.
    func botInformation(number: Int32) -> InfoString? {
        guard gameInformation.bots.indices.contains(Int(number)) else {
            services.print("\(Self.red)Invalid bot number: \(number)\n")
            return nil
        }
        return gameInformation.bots[Int(number)]
    }

    /// Returns the info of the bot with a name, in any case, or `nil` (`UI_GetBotInfoByName`).
    ///
    /// - Parameter name: The bot's name.
    /// - Returns: The info.
    func botInformation(name: String) -> InfoString? {
        gameInformation.bots.first { ($0.value(forKey: "name") ?? "").matchesIgnoringCase(name) }
    }

    /// The number of single-player tiers (`UI_GetNumSPTiers`).
    var singlePlayerTierCount: Int32 { gameInformation.singlePlayerArenaCount / GameInformation.arenasPerTier }

    /// Returns the player's best finish on a level and the skill it was at, both 0 if the level was never
    /// finished (`UI_GetBestScore`).
    ///
    /// The lowest skill with the best finish wins, as id checks each skill from 1 and keeps an equal finish.
    ///
    /// - Parameter level: The level's number.
    /// - Returns: The finish (1 to 8) and the skill (1 to 5), or `nil` for a level out of range.
    func bestScore(level: Int32) -> (score: Int32, skill: Int32)? {
        guard level >= 0, level <= Int32(gameInformation.arenas.count) else { return nil }
        var best: (score: Int32, skill: Int32) = (0, 0)
        for skill: Int32 in 1...5 {
            let scores = infoVariable("g_spScores\(skill)")
            let score = (scores.value(forKey: "l\(level)") ?? "").bytecodeInteger
            if score < 1 || score > 8 { continue }
            if best.score == 0 || score <= best.score {
                best = (score, skill)
            }
        }
        return best
    }

    /// Saves a finish on a level at the current skill if it is the best there (`UI_SetBestScore`).
    ///
    /// - Parameters:
    ///   - level: The level's number.
    ///   - score: The finish, 1 to 8; others are ignored.
    /// - Throws: `EngineError` when the variable can't be set.
    func setBestScore(level: Int32, score: Int32) throws(EngineError) {
        guard (1...8).contains(score) else { return }
        let skill = Int32(truncating: services.variableValue("g_spSkill"))
        guard (1...5).contains(skill) else { return }
        var scores = infoVariable("g_spScores\(skill)")
        let previous = (scores.value(forKey: "l\(level)") ?? "").bytecodeInteger
        if previous != 0, previous <= score { return }
        setInfoValue(&scores, String(score), forKey: "l\(level)")
        try services.setVariable("g_spScores\(skill)", to: scores.text)
    }

    /// Adds to the count of a medal (`UI_LogAwardData`).
    ///
    /// - Parameters:
    ///   - award: The award's number, 0 to 5.
    ///   - data: How many to add; 0 does nothing.
    /// - Throws: `EngineError` when the variable can't be set.
    func logAward(_ award: Int32, data: Int32) throws(EngineError) {
        guard data != 0 else { return }
        guard award <= GameInformation.lastAward else {
            services.print("\(Self.red)Bad award \(award) in UI_LogAwardData\n")
            return
        }
        var awards = infoVariable("g_spAwards")
        let previous = (awards.value(forKey: "a\(award)") ?? "").bytecodeInteger
        setInfoValue(&awards, String(previous &+ data), forKey: "a\(award)")
        try services.setVariable("g_spAwards", to: awards.text)
    }

    /// Returns the count of a medal (`UI_GetAwardLevel`).
    ///
    /// - Parameter award: The award's number.
    /// - Returns: The count.
    func awardLevel(_ award: Int32) -> Int32 {
        (infoVariable("g_spAwards").value(forKey: "a\(award)") ?? "").bytecodeInteger
    }

    /// Returns the tier a won level completes, 0 for training, or -1 (`UI_TierCompleted`).
    ///
    /// - Parameter levelWon: The level's number.
    /// - Returns: The tier's number from 1 when every level of it is won first, 0 for the training level, -1
    ///   otherwise.
    func tierCompleted(levelWon: Int32) -> Int32 {
        let tier = levelWon / GameInformation.arenasPerTier
        if tier == singlePlayerTierCount {
            let training = specialArenaInformation("training")
            if levelWon == (training?.value(forKey: "num") ?? "").bytecodeInteger { return 0 }
            guard let final = specialArenaInformation("final") else { return tier + 1 }
            return levelWon == (final.value(forKey: "num") ?? "").bytecodeInteger ? tier + 1 : -1
        }
        let first = tier * GameInformation.arenasPerTier
        for level in first..<(first + GameInformation.arenasPerTier) where bestScore(level: level)?.score != 1 {
            return -1
        }
        return tier + 1
    }

    /// Returns `true` and marks a tier's film as shown if it hasn't been; otherwise, `false`
    /// (`UI_ShowTierVideo`).
    ///
    /// - Parameter tier: The tier, from 1.
    /// - Returns: Whether the film is to be shown now.
    /// - Throws: `EngineError` when the variable can't be set.
    func showTierVideo(_ tier: Int32) throws(EngineError) -> Bool {
        guard tier > 0 else { return false }
        var videos = infoVariable("g_spVideos")
        if (videos.value(forKey: "tier\(tier)") ?? "").bytecodeInteger != 0 { return false }
        setInfoValue(&videos, "1", forKey: "tier\(tier)")
        try services.setVariable("g_spVideos", to: videos.text)
        return true
    }

    /// Returns `true` if a tier's film has been shown and may be watched again; otherwise, `false`
    /// (`UI_CanShowTierVideo`).
    ///
    /// - Parameter tier: The tier; the demo shows only tier 8's.
    /// - Returns: Whether the film can be shown.
    func canShowTierVideo(_ tier: Int32) -> Bool {
        guard tier != 0, !isDemoVersion || tier == 8 else { return false }
        return (infoVariable("g_spVideos").value(forKey: "tier\(tier)") ?? "").bytecodeInteger != 0
    }

    /// Returns the first level the player has not won, training first, or the final, or -1
    /// (`UI_GetCurrentGame`).
    ///
    /// - Returns: The level's number.
    func currentGame() -> Int32 {
        if let training = specialArenaInformation("training") {
            let level = (training.value(forKey: "num") ?? "").bytecodeInteger
            let rank = bestScore(level: level)?.score ?? 0
            if rank == 0 || rank > 1 { return level }
        }
        for level in 0..<max(gameInformation.singlePlayerArenaCount, 0) {
            let rank = bestScore(level: level)?.score ?? 0
            if rank == 0 || rank > 1 { return level }
        }
        guard let final = specialArenaInformation("final") else { return -1 }
        return (final.value(forKey: "num") ?? "").bytecodeInteger
    }

    /// Clears the scores, medals and films of single player (`UI_NewGame`).
    ///
    /// - Throws: `EngineError` when a variable can't be set.
    func newGame() throws(EngineError) {
        for name in ["g_spScores1", "g_spScores2", "g_spScores3", "g_spScores4", "g_spScores5"] {
            try services.setVariable(name, to: "")
        }
        try services.setVariable("g_spAwards", to: "")
        try services.setVariable("g_spVideos", to: "")
    }

    /// Wins every single-player level at skill 1 and marks every film as shown, for the `iamacheater` command
    /// (`UI_SPUnlock_f`).
    ///
    /// - Throws: `EngineError` when a variable can't be set.
    mutating func unlockSinglePlayer() throws(EngineError) {
        var scores = infoVariable("g_spScores1")
        let levels = gameInformation.singlePlayerArenaCount + gameInformation.specialArenaCount
        for level in 0..<max(levels, 0) {
            setInfoValue(&scores, "1", forKey: "l\(level)")
        }
        try services.setVariable("g_spScores1", to: scores.text)
        for tier: Int32 in 1...8 {
            _ = try showTierVideo(tier)
        }
        services.print("All levels unlocked at skill level 1\n")
        // `UI_SPLevelMenu_ReInit` only marks the level menu to be rebuilt.
        isLevelMenuReinitialised = true
    }

    /// Gives 100 of each medal, for the `iamamonkey` command (`UI_SPUnlockMedals_f`).
    ///
    /// - Throws: `EngineError` when the variable can't be set.
    func unlockMedals() throws(EngineError) {
        var awards = infoVariable("g_spAwards")
        for award in 0..<6 {
            setInfoValue(&awards, "100", forKey: "a\(award)")
        }
        try services.setVariable("g_spAwards", to: awards.text)
        services.print("All levels unlocked at 100\n")
    }
}
