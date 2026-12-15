// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws one player's line of the scoreboard: a flag, bot skill, handicap or tournament record, the
    /// head, the numbers and name, a highlight for the player's own line, and "READY" at intermission
    /// (`CG_DrawClientScore`, `cg_scoreboard.c`).
    ///
    /// - Parameters:
    ///   - y: The line's top in the layout.
    ///   - score: The line's row.
    ///   - colour: The colour of the small text and "READY".
    ///   - fade: The alpha of the line's text.
    ///   - isLarge: A Boolean value that indicates whether the line uses the large, 40-unit format.
    /// - Returns: `true` if the line is the player's own; otherwise, `false`.
    @discardableResult
    func drawClientScore(y: Int32, score: ScoreRow, colour: SIMD4<Float>, fade: Float, isLarge: Bool) -> Bool {
        if score.client < 0 || score.client >= level.maximumClients {
            print("Bad score->client: %i\n", .integer(score.client))
            return false
        }
        let information = level.clients[Int(score.client) & (Self.clientCount - 1)]
        let iconX = Float(Self.scoreboardBotIconX + Self.ratingWidth / 2)
        let headX = Float(Self.scoreboardHeadX + Self.ratingWidth / 2)
        let flagTeams: [(Powerup, Team)] = [(.neutralFlag, .free), (.redFlag, .red), (.blueFlag, .blue)]
        if let (_, team) = flagTeams.first(where: { information.powerups & (1 << Int32($0.0.rawValue)) != 0 }) {
            if isLarge {
                drawFlagModel(
                    x: iconX, y: Float(y - (32 - Self.bigCharacterSize) / 2), width: 32, height: 32,
                    team: team.rawValue, isForced2D: false)
            } else {
                drawFlagModel(x: iconX, y: Float(y), width: 16, height: 16, team: team.rawValue, isForced2D: false)
            }
        } else {
            drawSkillOrRecord(information, x: iconX, y: y, colour: colour, isLarge: isLarge)
        }
        let angles = Vector3(0, 180, 0)
        if isLarge {
            drawHead(
                x: headX, y: Float(y - (Self.iconSize - Self.bigCharacterSize) / 2), width: Float(Self.iconSize),
                height: Float(Self.iconSize), client: score.client, angles: angles)
        } else {
            drawHead(x: headX, y: Float(y), width: 16, height: 16, client: score.client, angles: angles)
        }
        let text: String
        if score.ping == -1 {
            text = QVMFormat.format(" connecting    %s", arguments: [.string(information.name)])
        } else if information.team == Team.spectator.rawValue {
            text = QVMFormat.format(
                " SPECT %3i %4i %s", arguments: [.integer(score.ping), .integer(score.time), .string(information.name)])
        } else {
            text = QVMFormat.format(
                "%5i %4i %4i %s",
                arguments: [
                    .integer(score.score), .integer(score.ping), .integer(score.time), .string(information.name),
                ])
        }
        guard let player = view.snapshot?.player else { return false }
        let isOwn = score.client == player.clientNumber
        if isOwn {
            let rank =
                player[.team] == Team.spectator.rawValue || level.gameType >= GameType.team.rawValue
                ? -1 : player[.rank] & ~Self.rankTiedFlag
            var highlight: SIMD4<Float> =
                switch rank {
                case 0: [0, 0, 0.7, 0]
                case 1: [0.7, 0, 0, 0]
                case 2: [0.7, 0.7, 0, 0]
                default: [0.7, 0.7, 0.7, 0]
                }
            highlight.w = fade * Float(0.7)
            fillRectangle(
                x: Float(Self.scoreLineX + Self.bigCharacterSize + Self.ratingWidth / 2), y: Float(y),
                width: Float(640 - Self.scoreLineX - Self.bigCharacterSize), height: Float(Self.bigCharacterSize + 1),
                colour: highlight)
        }
        drawBigString(x: Self.scoreLineX + Self.ratingWidth / 2, y: y, text: text, alpha: fade)
        if player[.clientsReady] & (1 << score.client) != 0 {
            drawBigString(x: Int32(truncating: iconX), y: y, text: "READY", colour: colour)
        }
        return isOwn
    }

    /// Draws a bot's skill icon, or a handicap, and a tournament's wins and losses, where a flag would go
    /// (part of `CG_DrawClientScore`).
    ///
    /// - Parameters:
    ///   - information: The player.
    ///   - x: The icon's left in the layout.
    ///   - y: The line's top in the layout.
    ///   - colour: The small text's colour.
    ///   - isLarge: A Boolean value that indicates whether the line uses the large format.
    private func drawSkillOrRecord(
        _ information: ClientInformation, x: Float, y: Int32, colour: SIMD4<Float>, isLarge: Bool
    ) {
        let isTournament = level.gameType == GameType.tournament.rawValue
        let left = Int32(truncating: x)
        if information.botSkill > 0, information.botSkill <= 5 {
            if variable(.drawIcons).integer != 0 {
                let shader = level.media.shaders.botSkills[Int(information.botSkill - 1)]
                if isLarge {
                    drawPicture(
                        x: x, y: Float(y - (32 - Self.bigCharacterSize) / 2), width: 32, height: 32, shader: shader)
                } else {
                    drawPicture(x: x, y: Float(y), width: 16, height: 16, shader: shader)
                }
            }
        } else if information.handicap < 100 {
            let text = QVMFormat.format("%i", arguments: [.integer(information.handicap)])
            drawSmallString(
                x: left, y: isTournament ? y - Self.smallCharacterHeight / 2 : y, text: text, colour: colour)
        }
        if isTournament {
            let text = QVMFormat.format(
                "%i/%i", arguments: [.integer(information.wins), .integer(information.losses)])
            let isBelow = information.handicap < 100 && information.botSkill == 0
            drawSmallString(
                x: left, y: isBelow ? y + Self.smallCharacterHeight / 2 : y, text: text, colour: colour)
        }
    }

    /// The scoreboard's score-line left edge (`SB_SCORELINE_X`).
    static let scoreLineX: Int32 = 112

    /// The width of the scoreboard's rating column (`SB_RATING_WIDTH`).
    static let ratingWidth: Int32 = 6 * bigCharacterSize

    /// The left of a line's bot icon or flag, before the rating offset (`SB_BOTICON_X`).
    static let scoreboardBotIconX: Int32 = 32

    /// The left of a line's head, before the rating offset (`SB_HEAD_X`).
    static let scoreboardHeadX: Int32 = 64
}
