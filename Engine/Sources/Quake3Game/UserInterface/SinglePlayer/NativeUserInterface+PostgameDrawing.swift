// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// The time each medal is presented alone, in milliseconds (`AWARD_PRESENTATION_TIME`).
    static let awardPresentationTime: Int32 = 2000

    /// The left of each medal shown, in the order earned (`medalLocations`, `ui_sppostgame.c`).
    static let medalLocations: [Int32] = [144, 448, 88, 504, 32, 560]

    /// Draws the single-player results: the podium's names, then by phase the winner's announcement, the
    /// medals one by one, and the medals with the buttons, or a tier's film; then the scoreboard if
    /// `ui_spScoreboard` is set (`UI_SPPostgameMenu_MenuDraw`, `ui_sppostgame.c`).
    ///
    /// The podium lasts five seconds, and the medals two seconds each and five in all at least. A new level on
    /// the server closes the results.
    ///
    /// - Throws: `EngineError` when the menu, a sound, a variable or a command fails.
    mutating func drawPostgameMenu() throws(EngineError) {
        guard serverIdentifier() == postgame.serverIdentifier else { return try popMenu() }
        let height = NativeClientGame.proportionalHeight
        if postgame.clientCount > 2 {
            drawProportionalString(
                x: 510, y: 480 - 64 - height, text: postgame.placeNames[2], style: .centre, colour: Self.colourWhite)
        }
        drawProportionalString(
            x: 130, y: 480 - 64 - height, text: postgame.placeNames[1], style: .centre, colour: Self.colourWhite)
        drawProportionalString(
            x: 320, y: 480 - 64 - 2 * height, text: postgame.placeNames[0], style: .centre, colour: Self.colourWhite)
        if postgame.phase == 1 {
            let timer = realTime - postgame.startTime
            if timer >= 1000, postgame.winnerSound != 0 {
                try services.startLocalSound(postgame.winnerSound, channel: Self.announcerChannel)
                postgame.winnerSound = 0
            }
            if timer < 5000 { return }
            postgame.phase = 2
            postgame.startTime = realTime
        }
        if postgame.phase == 2 {
            let timer = realTime - postgame.startTime
            if timer >= postgame.awardCount * Self.awardPresentationTime {
                if timer < 5000 { return }
                postgame.phase = 3
                postgame.startTime = realTime
            } else {
                try presentMedal(timer)
            }
        }
        if postgame.phase == 3 {
            if try showsTierFilm() { return }
            for index in 0..<3 { menus[.singlePlayerPostgame]?.items[index].flags.remove(.inactive) }
            drawPostgameMedals(Int(postgame.awardCount))
            try drawItems(of: .singlePlayerPostgame)
        }
        guard services.variableValue("ui_spScoreboard") != 0 else { return }
        let timer = realTime - postgame.scoreboardTime
        let first = postgame.clientCount <= 3 ? 0 : timer / 1500 % (postgame.clientCount + 2)
        for line: Int32 in 0..<3 {
            drawPostgameScoreLine(first + line, y: line * Self.smallHeight)
        }
    }

    /// Queues a tier's film the first time the tier is completed, or the demo's last film; returns `true` if
    /// one was queued; otherwise, `false`.
    ///
    /// The final tier's film is the ending, after which no level follows; another tier's film goes back to
    /// the level menu on that tier's first level.
    ///
    /// - Returns: Whether a film was queued.
    /// - Throws: `EngineError` when a variable or the command fails.
    private func showsTierFilm() throws(EngineError) -> Bool {
        if isDemoVersion {
            guard postgame.won == 1, try showTierVideo(8) else { return false }
            try services.setVariable("nextmap", to: "")
            try services.executeText("disconnect; cinematic demoEnd.RoQ\n", timing: .append)
            return true
        }
        guard postgame.won > -1, try showTierVideo(postgame.won + 1) else { return false }
        if postgame.won == postgame.lastTier {
            try services.setVariable("nextmap", to: "")
            try services.executeText("disconnect; cinematic end.RoQ\n", timing: .append)
            return true
        }
        try services.setVariableValue("ui_spSelection", to: Float(postgame.won * GameInformation.arenasPerTier))
        try services.setVariable("nextmap", to: "levelselect")
        try services.executeText("disconnect; cinematic tier\(postgame.won + 1).RoQ\n", timing: .append)
        return true
    }

    /// Draws the medal being presented, fading, over those before it, and plays its sound once
    /// (`UI_SPPostgameMenu_DrawAwardsPresentation`, `ui_sppostgame.c`).
    ///
    /// - Parameter timer: The time since the medals started, in milliseconds.
    /// - Throws: `EngineError` when the sound fails.
    private mutating func presentMedal(_ timer: Int32) throws(EngineError) {
        let number = Int(timer / Self.awardPresentationTime)
        let elapsed = timer % Self.awardPresentationTime
        let alpha = Float(Self.awardPresentationTime - elapsed) / Float(Self.awardPresentationTime)
        let medal = Int(postgame.awardsEarned[number])
        drawProportionalString(
            x: 320, y: 64, text: Self.medalNames[medal], style: .centre, colour: SIMD4(1, 1, 1, alpha))
        drawPostgameMedals(number + 1)
        guard !postgame.playedSound[number] else { return }
        postgame.playedSound[number] = true
        let sound = try services.registerSound(MenuArt.medalSounds[medal], isCompressed: false)
        try services.startLocalSound(sound, channel: Self.announcerChannel)
    }

    /// Draws the first medals earned with their counts: accuracy as a percentage, others unless 1
    /// (`UI_SPPostgameMenu_DrawAwardsMedals`, `ui_sppostgame.c`).
    ///
    /// - Parameter count: How many medals to draw.
    private func drawPostgameMedals(_ count: Int) {
        for index in 0..<count {
            let x = Self.medalLocations[index]
            let medal = Int(postgame.awardsEarned[index])
            let amount = postgame.awardLevels[index]
            drawNamedPicture(x: Float(x), y: 64, width: 48, height: 48, name: MenuArt.medals[medal])
            let text: String
            if medal == 0 {
                text = "\(amount)%"
            } else {
                if amount == 1 { continue }
                text = "\(amount)"
            }
            drawString(x: x + 24, y: 64 + 52, text: text, style: .centre, colour: Self.colourYellow)
        }
    }

    /// Draws one line of the scoreboard: the rank, marked when tied, the name and the score
    /// (`UI_SPPostgameMenu_MenuDrawScoreLine`, `ui_sppostgame.c`).
    ///
    /// The lines turn with a gap of two empty lines after the last player.
    ///
    /// - Parameters:
    ///   - line: The player's place on the scoreboard, counted on past the gap.
    ///   - y: The line's top.
    private func drawPostgameScoreLine(_ line: Int32, y: Int32) {
        var index = line
        if index > postgame.clientCount + 1 { index -= postgame.clientCount + 2 }
        guard index < postgame.clientCount, index >= 0 else { return }
        var rank = postgame.ranks[Int(index)]
        let style: TextStyle = .smallFont
        if rank & NativeGame.rankTiedFlag != 0 {
            drawString(x: 640 - 31 * Self.smallWidth, y: y, text: "(tie)", style: style, colour: Self.colourWhite)
            rank &= ~NativeGame.rankTiedFlag
        }
        let player = information(Self.playersString + postgame.clientNumbers[Int(index)])
        let name = String(gameBytes: Array(NativeGame.value(of: "n", in: player).gameBytes.prefix(63)))
            .withoutColourCodes
        let text = QVMFormat.format(
            "#%i: %-16s %2i", .integer(rank + 1), .string(name), .integer(postgame.scores[Int(index)]))
        drawString(x: 640 - 25 * Self.smallWidth, y: y, text: text, style: style, colour: Self.colourWhite)
    }
}
