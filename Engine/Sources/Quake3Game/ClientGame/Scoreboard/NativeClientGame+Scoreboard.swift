// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws the scoreboard while the scores button is held, while dead or at intermission, and for a
    /// moment after, and loads deferred players once it has shown for ten frames
    /// (`CG_DrawOldScoreboard`, `cg_scoreboard.c`).
    ///
    /// ```swift
    /// screen.isScoreboardShowing = try drawScoreboard()
    /// ```
    ///
    /// - Returns: `true` if the scoreboard was drawn; otherwise, `false`.
    /// - Throws: `EngineError` when a deferred player can't be loaded.
    mutating func drawScoreboard() throws(EngineError) -> Bool {
        let movementType = view.predictedPlayerState.movementType
        let isIntermission = movementType == MovementType.intermission.rawValue
        if variable(.paused).integer != 0
            || (level.gameType == GameType.singlePlayer.rawValue && isIntermission)
        {
            view.deferredPlayerLoading = 0
            return false
        }
        if screen.warmup != 0, !screen.isShowingScores { return false }
        let colour: SIMD4<Float>
        if screen.isShowingScores || movementType == MovementType.dead.rawValue || isIntermission {
            colour = [1, 1, 1, 1]
        } else if let faded = fadeColour(start: screen.scoreFadeTime, total: Self.fadeTime) {
            colour = faded
        } else {
            view.deferredPlayerLoading = 0
            screen.killerName = ""
            return false
        }
        // id takes the fade from the colour's red, which is always 1.
        let fade = colour.x
        drawScoreboardTitles(fade: fade)
        let shaders = level.media.shaders
        let header = Float(Self.scoreboardHeader)
        let half = Self.ratingWidth / 2
        let scoreX = Self.scoreLineX + Self.bigCharacterSize
        drawPicture(x: Float(scoreX + half), y: header, width: 64, height: 32, shader: shaders.scoreboardScore)
        let columns = [
            (12, 8, shaders.scoreboardPing), (17, 8, shaders.scoreboardTime), (22, 0, shaders.scoreboardName),
        ]
        for (characters, extra, shader) in columns {
            let x = Self.scoreLineX + Int32(characters) * Self.bigCharacterSize + Int32(extra) - half
            drawPicture(x: Float(x), y: header, width: 64, height: 32, shader: shader)
        }
        let isCrowded = screen.scoreCount > Self.normalLineCapacity
        var capacity = isCrowded ? Self.crowdedLineCapacity : Self.normalLineCapacity
        let lineHeight = isCrowded ? Self.crowdedLineHeight : Self.normalLineHeight
        let topBorder: Int32 = isCrowded ? 8 : 16
        var y = Self.scoreboardTop
        var isLocalDrawn = false
        func list(_ team: Team) -> Int32 {
            let drawn = teamScoreboard(
                y: y, team: team.rawValue, fade: fade, capacity: capacity, lineHeight: lineHeight)
            isLocalDrawn = isLocalDrawn || drawn.hasLocal
            return drawn.count
        }
        if level.gameType >= GameType.team.rawValue {
            y += lineHeight / 2
            let order: [Team] = screen.teamScores[0] >= screen.teamScores[1] ? [.red, .blue] : [.blue, .red]
            for team in order {
                let count = list(team)
                drawTeamBackground(
                    x: 0, y: y - topBorder, width: 640, height: count * lineHeight + 16, alpha: 0.33,
                    team: team.rawValue)
                y += count * lineHeight + Self.bigCharacterSize
                capacity -= count
            }
            y += list(.spectator) * lineHeight + Self.bigCharacterSize
        } else {
            let players = list(.free)
            y += players * lineHeight + Self.bigCharacterSize
            capacity -= players
            y += list(.spectator) * lineHeight + Self.bigCharacterSize
        }
        if !isLocalDrawn, let own = view.snapshot?.player.clientNumber,
            let row = screen.scores.prefix(Int(screen.scoreCount)).first(where: { $0.client == own })
        {
            drawClientScore(y: y, score: row, colour: colour, fade: fade, isLarge: lineHeight == Self.normalLineHeight)
        }
        view.deferredPlayerLoading += 1
        if view.deferredPlayerLoading > 10 { try loadDeferredPlayers() }
        return true
    }

    /// Draws who fragged the player and the player's place, or the teams' scores, above the scoreboard
    /// (the titles of `CG_DrawOldScoreboard`).
    ///
    /// - Parameter fade: The text's alpha.
    private func drawScoreboardTitles(fade: Float) {
        func centred(_ text: String, y: Int32) {
            drawBigString(x: (640 - Self.drawnLength(text) * Self.bigCharacterSize) / 2, y: y, text: text, alpha: fade)
        }
        if !screen.killerName.isEmpty {
            centred(QVMFormat.format("Fragged by %s", arguments: [.string(screen.killerName)]), y: 40)
        }
        guard let player = view.snapshot?.player else { return }
        if level.gameType < GameType.team.rawValue {
            if player[.team] != Team.spectator.rawValue {
                centred(
                    QVMFormat.format(
                        "%s place with %i",
                        arguments: [.string(Self.placeString(rank: player[.rank] + 1)), .integer(player[.score])]),
                    y: 60)
            }
        } else {
            let red = screen.teamScores[0]
            let blue = screen.teamScores[1]
            let text =
                if red == blue {
                    QVMFormat.format("Teams are tied at %i", arguments: [.integer(red)])
                } else if red >= blue {
                    QVMFormat.format("Red leads %i to %i", arguments: [.integer(red), .integer(blue)])
                } else {
                    QVMFormat.format("Blue leads %i to %i", arguments: [.integer(blue), .integer(red)])
                }
            centred(text, y: 60)
        }
    }

    /// Draws the scoreboard lines of one team's players, in the server's order (`CG_TeamScoreboard`).
    ///
    /// - Parameters:
    ///   - y: The first line's top in the layout.
    ///   - team: The team.
    ///   - fade: The text's alpha.
    ///   - capacity: The most lines to draw.
    ///   - lineHeight: The height of a line.
    /// - Returns: The number of lines drawn, and whether one was the player's own.
    private func teamScoreboard(
        y: Int32, team: Int32, fade: Float, capacity: Int32, lineHeight: Int32
    ) -> (count: Int32, hasLocal: Bool) {
        var count: Int32 = 0
        var hasLocal = false
        for row in screen.scores.prefix(Int(screen.scoreCount)) where count < capacity {
            if level.clients[Int(row.client) & (Self.clientCount - 1)].team != team { continue }
            let isOwn = drawClientScore(
                y: y + lineHeight * count, score: row, colour: [1, 1, 1, fade], fade: fade,
                isLarge: lineHeight == Self.normalLineHeight)
            hasLocal = hasLocal || isOwn
            count += 1
        }
        return (count, hasLocal)
    }

    /// The top of the scoreboard's column headings (`SB_HEADER`).
    static let scoreboardHeader: Int32 = 86

    /// The top of the scoreboard's first line (`SB_TOP`).
    static let scoreboardTop: Int32 = scoreboardHeader + 32

    /// The height of a line in the large format (`SB_NORMAL_HEIGHT`).
    static let normalLineHeight: Int32 = 40

    /// The height of a line in the small format, used when the large one can't hold everyone
    /// (`SB_INTER_HEIGHT`).
    static let crowdedLineHeight: Int32 = 16

    /// The lines the large format holds above the status bar (`SB_MAXCLIENTS_NORMAL`).
    static let normalLineCapacity: Int32 = (420 - scoreboardTop) / normalLineHeight

    /// The lines the small format holds above the status bar (`SB_MAXCLIENTS_INTER`).
    static let crowdedLineCapacity: Int32 = (420 - scoreboardTop) / crowdedLineHeight - 1
}
