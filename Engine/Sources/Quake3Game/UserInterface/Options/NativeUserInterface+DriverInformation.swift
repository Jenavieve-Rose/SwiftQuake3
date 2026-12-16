// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// The most extensions the driver information lists (`numstrings < 40`, `ui_video.c`).
    static let maximumExtensions = 40

    /// Opens the driver information: the renderer's names, its pixel format and its extensions in two columns
    /// (`UI_DriverInfo_Menu`, `ui_video.c`).
    ///
    /// Only the first 1,023 bytes of the extensions are read; a name longer than 32 bytes ends in `>` in place
    /// of its last byte.
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func driverInformationMenu() throws(EngineError) {
        registerPictures(MenuArt.framesAndBack)
        menus[.driverInformation] = MenuFramework(draw: .driverInformation, isFullscreen: true)
        var lines: [String] = []
        let bytes = Array(graphics.extensions.gameBytes.prefix(1023))
        for word in bytes.split(separator: UInt8(ascii: " ")) where lines.count < Self.maximumExtensions {
            var name = Array(word)
            if name.count > 32 { name[name.count - 1] = UInt8(ascii: ">") }
            lines.append(String(gameBytes: name))
        }
        driverExtensions = lines
        for item in titleAndFrames("DRIVER INFO") { try addItem(item, to: .driverInformation) }
        try addItem(
            button(
                "menu/art/back_0", focus: "menu/art/back_1", identifier: 100, callback: .driverInformation,
                onRight: false),
            to: .driverInformation)
        try pushMenu(.driverInformation)
    }

    /// Closes the driver information when its back button is chosen (`DriverInfo_Event`).
    ///
    /// - Parameter event: What happened to the button; only choosing it does anything.
    /// - Throws: `EngineError` when the menu can't be closed.
    mutating func driverInformationEvent(_ event: MenuEvent) throws(EngineError) {
        guard event == .activated else { return }
        try popMenu()
    }

    /// Draws the driver information over its items (`DriverInfo_MenuDraw`).
    ///
    /// - Throws: `EngineError` when an item's drawing stops the level.
    mutating func drawDriverInformation() throws(EngineError) {
        try drawItems(of: .driverInformation)
        let heading: TextStyle = [.centre, .smallFont]
        drawString(x: 320, y: 80, text: "VENDOR", style: heading, colour: Self.colourRed)
        drawString(x: 320, y: 152, text: "PIXELFORMAT", style: heading, colour: Self.colourRed)
        drawString(x: 320, y: 192, text: "EXTENSIONS", style: heading, colour: Self.colourRed)
        drawString(x: 320, y: 96, text: graphics.vendorName, style: heading, colour: Self.textNormal)
        drawString(x: 320, y: 112, text: graphics.versionName, style: heading, colour: Self.textNormal)
        drawString(x: 320, y: 128, text: graphics.rendererName, style: heading, colour: Self.textNormal)
        let format =
            "color(\(graphics.colourBits)-bits) Z(\(graphics.depthBits)-bits) stencil(\(graphics.stencilBits)-bits)"
        drawString(x: 320, y: 168, text: format, style: heading, colour: Self.textNormal)
        var y: Int32 = 208
        for pair in 0..<(driverExtensions.count / 2) {
            drawString(
                x: 316, y: y, text: driverExtensions[pair * 2], style: [.right, .smallFont], colour: Self.textNormal)
            drawString(
                x: 324, y: y, text: driverExtensions[pair * 2 + 1], style: .smallFont, colour: Self.textNormal)
            y += Self.smallHeight
        }
        if driverExtensions.count % 2 == 1, let last = driverExtensions.last {
            drawString(x: 320, y: y, text: last, style: heading, colour: Self.textNormal)
        }
    }
}
