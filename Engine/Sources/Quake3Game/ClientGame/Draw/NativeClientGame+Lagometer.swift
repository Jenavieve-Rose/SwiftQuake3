// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Records how far this frame's time is past the latest snapshot (`CG_AddLagometerFrameInfo`, `cg_draw.c`).
    mutating func addLagometerFrameInformation() {
        screen.meters.addFrame(offset: view.time - view.latestSnapshotTime)
    }

    /// Records a snapshot's ping and flags for the lagometer, or a dropped one
    /// (`CG_AddLagometerSnapshotInfo`, `cg_draw.c`).
    ///
    /// - Parameter snapshot: The snapshot, or `nil` for one that never arrived.
    mutating func addLagometerSnapshotInformation(_ snapshot: ClientGameSnapshot?) {
        screen.meters.addSnapshot(ping: snapshot?.ping, flags: snapshot?.flags ?? 0)
    }

    /// Draws "Connection Interrupted" and a blinking network icon while no command has reached the server
    /// for a while (`CG_DrawDisconnect`, `cg_draw.c`).
    ///
    /// A command too old for the client to keep reads as empty, so nothing is drawn; id reads an
    /// uninitialised command there.
    ///
    /// - Throws: `EngineError` when the command can't be read.
    private func drawDisconnect() throws(EngineError) {
        guard let player = view.snapshot?.player else { return }
        let number = services.currentCommandNumber() - Self.commandBackup + 1
        let command = try services.userCommand(number) ?? UserCommand()
        if command.serverTime <= player.commandTime || command.serverTime > view.time { return }
        let text = "Connection Interrupted"
        let width = Self.drawnLength(text) * Self.bigCharacterSize
        drawBigString(x: 320 - width / 2, y: 100, text: text, alpha: 1)
        if (view.time >> 9) & 1 != 0 { return }
        drawPicture(
            x: 640 - 48, y: 480 - 48, width: 48, height: 48,
            shader: services.registerShader("gfx/2d/net.tga", hasMipmaps: true))
    }

    /// Draws the lagometer in the bottom-right corner, or only the disconnect warning when it is off or
    /// the server is local (`CG_DrawLagometer`, `cg_draw.c`).
    ///
    /// The top half shows each frame's distance from the latest snapshot: yellow above the middle for
    /// extrapolation, blue below for interpolation. The bottom half shows each snapshot's ping, green, or
    /// yellow when the server held it back for the rate, and a full red bar for a dropped one.
    ///
    /// - Throws: `EngineError` when the last command can't be read.
    mutating func drawLagometer() throws(EngineError) {
        if variable(.lagometer).integer == 0 || level.isLocalServer {
            try drawDisconnect()
            return
        }
        services.setColour(nil)
        drawPicture(x: 640 - 48, y: 480 - 48, width: 48, height: 48, shader: level.media.shaders.lagometerShader)
        let box = adjusted(x: 640 - 48, y: 480 - 48, width: 48, height: 48)
        let white = level.media.shaders.whiteShader
        let meters = screen.meters
        let mask = ClientGameMeters.sampleMask
        var colour = -1
        func setColour(_ wanted: Int, _ code: Int) {
            if colour != wanted {
                colour = wanted
                services.setColour(Self.colourTable[code])
            }
        }
        func bar(_ left: Float, _ top: Float, _ height: Float) {
            services.drawStretchPicture(
                x: left, y: top, width: 1, height: height, textureCoordinates: .zero, shader: white)
        }
        var range = box.height / 3
        let middle = box.y + range
        var scale = range / Self.lagometerRange
        var column: Int32 = 0
        while Float(column) < box.width {
            var value = Float(meters.frameSamples[Int((meters.frameCount - 1 - column) & mask)]) * scale
            let left = box.x + box.width - Float(column)
            if value > 0 {
                setColour(1, Self.yellow)
                value = min(value, range)
                bar(left, middle - value, value)
            } else if value < 0 {
                setColour(2, Self.blue)
                value = min(-value, range)
                bar(left, middle, value)
            }
            column += 1
        }
        range = box.height / 2
        scale = range / Self.lagometerPing
        column = 0
        while Float(column) < box.width {
            let slot = Int((meters.snapshotCount - 1 - column) & mask)
            var value = Float(meters.snapshotSamples[slot])
            let left = box.x + box.width - Float(column)
            if value > 0 {
                if meters.snapshotFlags[slot] & Self.rateDelayedFlag != 0 {
                    setColour(5, Self.yellow)
                } else {
                    setColour(3, Self.green)
                }
                value = min(value * scale, range)
                bar(left, box.y + box.height - value, value)
            } else if value < 0 {
                setColour(4, Self.red)
                bar(left, box.y + box.height - range, range)
            }
            column += 1
        }
        services.setColour(nil)
        if variable(.noPrediction).integer != 0 || variable(.synchronousClients).integer != 0 {
            drawBigString(x: Int32(truncating: box.x), y: Int32(truncating: box.y), text: "snc", alpha: 1)
        }
        try drawDisconnect()
    }

    /// The milliseconds of extrapolation that fill the lagometer's top third (`MAX_LAGOMETER_RANGE`).
    static let lagometerRange: Float = 300

    /// The ping that fills the lagometer's bottom half, in milliseconds (`MAX_LAGOMETER_PING`).
    static let lagometerPing: Float = 900

    /// The snapshot flag of a snapshot the server held back for the client's rate (`SNAPFLAG_RATE_DELAYED`).
    static let rateDelayedFlag: Int32 = 1

    /// The colour code of red (`COLOR_RED`).
    static let red = 1

    /// The colour code of green (`COLOR_GREEN`).
    static let green = 2

    /// The colour code of yellow (`COLOR_YELLOW`).
    static let yellow = 3

    /// The colour code of blue (`COLOR_BLUE`).
    static let blue = 4
}
