// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeClientGame {
    /// Shows a message in the middle of the screen for `cg_centertime` seconds (`CG_CenterPrint`, `cg_draw.c`).
    ///
    /// ```swift
    /// centrePrint("You fragged Sarge", y: Self.obituaryLine, characterWidth: Self.bigCharacterSize)
    /// ```
    ///
    /// - Parameters:
    ///   - text: The message, with colour codes and `\n` between its lines.
    ///   - y: The layout row the message is centred on.
    ///   - characterWidth: The characters' width in the layout; their height is half as much again.
    mutating func centrePrint(_ text: String, y: Int32, characterWidth: Int32) {
        screen.centrePrint = Self.limited(text, to: 1024)
        screen.centrePrintTime = view.time
        screen.centrePrintY = y
        screen.centrePrintCharacterWidth = characterWidth
        screen.centrePrintLineCount = 1 + Int32(screen.centrePrint.gameBytes.count { $0 == UInt8(ascii: "\n") })
    }

    /// Draws the centre print, fading at the end, with at most 50 characters a line
    /// (`CG_DrawCenterString`, `cg_draw.c`).
    func drawCentreString() {
        if screen.centrePrintTime == 0 { return }
        let total = Int32(truncating: 1000 * variable(.centreTime).value)
        guard let colour = fadeColour(start: screen.centrePrintTime, total: total) else { return }
        services.setColour(colour)
        let width = screen.centrePrintCharacterWidth
        var y = screen.centrePrintY - screen.centrePrintLineCount * Self.bigCharacterSize / 2
        let lines = Array(screen.centrePrint.gameBytes).split(
            separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        for line in lines {
            let text = String(gameBytes: line.prefix(50))
            let x = (640 - width * Self.drawnLength(text)) / 2
            drawString(
                x: x, y: y, text: text, colour: colour, isColourForced: false, hasShadow: true,
                characterWidth: width, characterHeight: Int32(truncating: Float(width) * 1.5), maximumCount: 0)
            y = Int32(truncating: Float(y) + Float(width) * 1.5)
        }
        services.setColour(nil)
    }

    /// Draws the warmup: who plays whom or the game type, and the countdown, with its announcer's count
    /// (`CG_DrawWarmup`, `cg_draw.c`).
    mutating func drawWarmup() {
        var seconds = screen.warmup
        if seconds == 0 { return }
        let white: SIMD4<Float> = [1, 1, 1, 1]
        if seconds < 0 {
            let text = "Waiting for players"
            drawBigString(x: 320 - Self.drawnLength(text) * Self.bigCharacterSize / 2, y: 24, text: text, alpha: 1)
            screen.warmupCount = 0
            return
        }
        func title(_ text: String, y: Int32, heightScale: Float) {
            let length = Self.drawnLength(text)
            let width = length > 640 / Self.giantCharacterWidth ? 640 / length : Self.giantCharacterWidth
            drawString(
                x: 320 - length * width / 2, y: y, text: text, colour: white, isColourForced: false, hasShadow: true,
                characterWidth: width, characterHeight: Int32(truncating: Float(width) * heightScale), maximumCount: 0)
        }
        if level.gameType == GameType.tournament.rawValue {
            let players = level.clients.prefix(Int(level.maximumClients)).filter {
                $0.isValid && $0.team == Team.free.rawValue
            }
            // id keeps the first free player and the last.
            if players.count >= 2, let first = players.first, let last = players.last {
                title(
                    QVMFormat.format("%s vs %s", arguments: [.string(first.name), .string(last.name)]), y: 20,
                    heightScale: 1.5)
            }
        } else {
            let names: [Int32: String] = [
                GameType.freeForAll.rawValue: "Free For All", GameType.team.rawValue: "Team Deathmatch",
                GameType.captureTheFlag.rawValue: "Capture the Flag",
            ]
            title(names[level.gameType] ?? "", y: 25, heightScale: Float(1.1))
        }
        seconds = (seconds - view.time) / 1000
        if seconds < 0 {
            screen.warmup = 0
            seconds = 0
        }
        let text = QVMFormat.format("Starts in: %i", arguments: [.integer(seconds + 1)])
        if seconds != screen.warmupCount {
            screen.warmupCount = seconds
            let sounds = level.media.sounds
            let counts = [sounds.count1Sound, sounds.count2Sound, sounds.count3Sound]
            if counts.indices.contains(Int(seconds)) {
                services.startLocalSound(counts[Int(seconds)], channel: SoundChannel.announcer.rawValue)
            }
        }
        let width: Int32 =
            switch screen.warmupCount {
            case 0: 28
            case 1: 24
            case 2: 20
            default: 16
            }
        drawString(
            x: 320 - Self.drawnLength(text) * width / 2, y: 70, text: text, colour: white, isColourForced: false,
            hasShadow: true, characterWidth: width, characterHeight: Int32(truncating: Float(width) * 1.5),
            maximumCount: 0)
    }
}
