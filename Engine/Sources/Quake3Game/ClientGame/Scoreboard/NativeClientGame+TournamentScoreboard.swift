// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws the full-screen scoreboard a tournament spectator sees between matches, asking the server
    /// for scores every two seconds (`CG_DrawOldTourneyScoreboard`, `cg_scoreboard.c`).
    ///
    /// The text is drawn in the same black as the background, as in id; only its shadow shows.
    ///
    /// - Throws: `EngineError` when the score request can't be sent.
    mutating func drawTournamentScoreboard() throws(EngineError) {
        if screen.scoresRequestTime + 2000 < view.time {
            screen.scoresRequestTime = view.time
            try services.sendClientCommand("score")
        }
        let black: SIMD4<Float> = [0, 0, 0, 1]
        fillRectangle(x: 0, y: 0, width: 640, height: 480, colour: black)
        let message = configurationString(GameConfigurationStrings.messageOfTheDay)
        centreGiantLine(y: 8, text: message.isEmpty ? "Scoreboard" : message)
        var ones = view.time / 1000
        let minutes = ones / 60
        ones %= 60
        let tens = ones / 10
        ones %= 10
        centreGiantLine(
            y: 64, text: QVMFormat.format("%i:%i%i", arguments: [.integer(minutes), .integer(tens), .integer(ones)]))
        var y: Int32 = 160
        func line(_ name: String, _ score: Int32) {
            drawGiant(x: 8, y: y, text: name, colour: black)
            let text = QVMFormat.format("%i", arguments: [.integer(score)])
            drawGiant(x: 632 - Self.giantCharacterWidth * Int32(text.gameBytes.count), y: y, text: text, colour: black)
        }
        if level.gameType >= GameType.team.rawValue {
            line("Red Team", screen.teamScores[0])
            y += 64
            line("Blue Team", screen.teamScores[1])
        } else {
            for client in level.clients where client.isValid && client.team == Team.free.rawValue {
                line(client.name, client.score)
                y += 64
            }
        }
    }

    /// Draws a line of giant white text centred across the screen (`CG_CenterGiantLine`, `cg_scoreboard.c`).
    ///
    /// - Parameters:
    ///   - y: The line's top in the layout.
    ///   - text: The text.
    private func centreGiantLine(y: Int32, text: String) {
        let x = Float(0.5) * Float(640 - Self.giantCharacterWidth * Self.drawnLength(text))
        drawGiant(x: Int32(truncating: x), y: y, text: text, colour: [1, 1, 1, 1])
    }

    /// Draws giant text in one colour with a shadow (`CG_DrawStringExt` with giant characters).
    ///
    /// - Parameters:
    ///   - x: The left in the layout.
    ///   - y: The top in the layout.
    ///   - text: The text; its colour codes are ignored.
    ///   - colour: The colour.
    private func drawGiant(x: Int32, y: Int32, text: String, colour: SIMD4<Float>) {
        drawString(
            x: x, y: y, text: text, colour: colour, isColourForced: true, hasShadow: true,
            characterWidth: Self.giantCharacterWidth, characterHeight: Self.giantCharacterHeight, maximumCount: 0)
    }
}
