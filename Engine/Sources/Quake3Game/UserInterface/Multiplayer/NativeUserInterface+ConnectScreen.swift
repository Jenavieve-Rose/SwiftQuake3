// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// The client's connection states the connection screen tells apart (`connstate_t`, `client.h`).
    ///
    /// The screen reads the state as a number from ``UserInterfaceClientState/connectionState``; these are
    /// the states that get a progress line, and any other draws none.
    private enum ConnectionStage: Int32 {
        /// Asking for a challenge (`CA_CONNECTING`).
        case connecting = 3

        /// Challenged, asking to connect (`CA_CHALLENGING`).
        case challenging = 4

        /// Connected, waiting for the game state or downloading (`CA_CONNECTED`).
        case connected = 5
    }

    /// Draws the connection screen: the map being loaded, the server, the news, why a connection failed, and
    /// the connection's progress or a download's (`UI_DrawConnectScreen`, `ui_connect.c`).
    ///
    /// The menu media are loaded again each time, as id does. Over the loading level the background is left
    /// out; from loading on, only the map, the server and the news are drawn.
    ///
    /// ```swift
    /// try ui.drawConnectScreen(isOverlay: false)
    /// ```
    ///
    /// - Parameter isOverlay: Whether it is drawn over the loading level.
    /// - Throws: `EngineError` when the media can't be loaded.
    mutating func drawConnectionScreen(isOverlay: Bool) throws(EngineError) {
        try cacheMenuMedia()
        if !isOverlay {
            services.setColour(Self.colourWhite)
            drawHandlePicture(x: 0, y: 0, width: 640, height: 480, shader: media.background)
        }
        let state = services.clientState()
        if let information = services.configurationString(Self.serverInformationString) {
            let text = String(gameBytes: Array(information.gameBytes.prefix(Int(Self.informationCapacity) - 1)))
            drawProportionalString(
                x: 320, y: 16, text: "Loading \(NativeGame.value(of: "mapname", in: text))",
                style: [.bigFont, .centre, .dropShadow], colour: Self.colourWhite)
        }
        let small: TextStyle = [.centre, .smallFont, .dropShadow]
        drawProportionalString(
            x: 320, y: 64, text: "Connecting to \(state.serverName)", style: small, colour: Self.menuText)
        drawProportionalString(
            x: 320, y: 480 - 32, text: NativeGame.value(of: "motd", in: state.updateInformation), style: small,
            colour: Self.menuText)
        if state.connectionState < ConnectionStage.connected.rawValue {
            drawProportionalWrapped(
                x: 320, y: 192, maximumWidth: 630, lineStep: 20, text: state.message, style: small,
                colour: Self.menuText)
        }
        let text: String
        switch ConnectionStage(rawValue: state.connectionState) {
        case .connecting: text = "Awaiting challenge...\(state.connectPacketCount)"
        case .challenging: text = "Awaiting connection...\(state.connectPacketCount)"
        case .connected:
            let download = String(gameBytes: Array(services.variableText("cl_downloadName").gameBytes.prefix(1023)))
            if !download.isEmpty {
                drawDownloadInformation(download)
                return
            }
            text = "Awaiting gamestate..."
        case nil: return
        }
        drawProportionalString(x: 320, y: 128, text: text, style: small, colour: Self.colourWhite)
    }

    /// Draws a download's name and share done, the time left and the rate (`UI_DisplayDownloadInfo`,
    /// `ui_connect.c`).
    ///
    /// The time and the rate are estimated once 4 KB have come and the download's start is known.
    ///
    /// - Parameter name: The file downloading.
    private func drawDownloadInformation(_ name: String) {
        let style: TextStyle = [.smallFont, .dropShadow]
        let size = Int32(truncating: services.variableValue("cl_downloadSize"))
        let count = Int32(truncating: services.variableValue("cl_downloadCount"))
        let start = Int32(truncating: services.variableValue("cl_downloadTime"))
        let labels = ["Downloading:", "Estimated time left:", "Transfer rate:"]
        let scale = Self.proportionalSizeScale(style)
        let left = labels.map { Int32(truncating: Float(NativeClientGame.proportionalWidth($0)) * scale) }.max() ?? 0
        let column = left + 16
        for (label, y) in zip(labels, [Int32(128), 160, 224]) {
            drawProportionalString(x: 8, y: y, text: label, style: style, colour: Self.colourWhite)
        }
        let title = size > 0 ? QVMFormat.format("%s (%d%%)", .string(name), .integer(count &* 100 / size)) : name
        drawProportionalString(x: column, y: 128, text: title, style: style, colour: Self.colourWhite)
        let done = Self.readableSize(count)
        let total = Self.readableSize(size)
        func draw(_ text: String, _ y: Int32) {
            drawProportionalString(x: column, y: y, text: text, style: style, colour: Self.colourWhite)
        }
        if count < 4096 || start == 0 {
            draw("estimating", 160)
            draw("(\(done) of \(total) copied)", 192)
            return
        }
        let seconds = (realTime - start) / 1000
        let rate = seconds != 0 ? count / seconds : 0
        if size != 0, rate != 0 {
            var left = size / rate
            left = (left - ((count / 1024) &* left) / (size / 1024)) &* 1000
            draw(Self.readableTime(left), 160)
            draw("(\(done) of \(total) copied)", 192)
        } else {
            draw("estimating", 160)
            draw(size != 0 ? "(\(done) of \(total) copied)" : "(\(done) copied)", 192)
        }
        if rate != 0 { draw("\(Self.readableSize(rate))/Sec", 224) }
    }

    /// Returns a size in bytes as gigabytes, megabytes or kilobytes with id's rounding down
    /// (`UI_ReadableSize`, `ui_connect.c`).
    ///
    /// ```swift
    /// NativeUserInterface.readableSize(1_572_864)  // "1.50 MB"
    /// ```
    ///
    /// - Parameter value: The size in bytes.
    /// - Returns: The text.
    static func readableSize(_ value: Int32) -> String {
        let (giga, mega, kilo): (Int32, Int32, Int32) = (1024 * 1024 * 1024, 1024 * 1024, 1024)
        if value > giga {
            return QVMFormat.format("%d.%02d GB", .integer(value / giga), .integer((value % giga) &* 100 / giga))
        }
        if value > mega {
            return QVMFormat.format("%d.%02d MB", .integer(value / mega), .integer((value % mega) &* 100 / mega))
        }
        return value > kilo ? "\(value / kilo) KB" : "\(value) bytes"
    }

    /// Returns a time in milliseconds as hours and minutes, minutes and seconds, or seconds (`UI_PrintTime`,
    /// `ui_connect.c`).
    ///
    /// ```swift
    /// NativeUserInterface.readableTime(125_000)  // "2 min 5 sec"
    /// ```
    ///
    /// - Parameter time: The time in milliseconds.
    /// - Returns: The text.
    static func readableTime(_ time: Int32) -> String {
        let seconds = time / 1000
        if seconds > 3600 { return "\(seconds / 3600) hr \(seconds % 3600 / 60) min" }
        if seconds > 60 { return "\(seconds / 60) min \(seconds % 60) sec" }
        return "\(seconds) sec"
    }
}
