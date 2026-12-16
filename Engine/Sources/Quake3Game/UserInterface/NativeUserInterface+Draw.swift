// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Pictures and rectangles in the 640 by 480 layout, and the menus' colours (`ui_atoms.c`, `ui_qmenu.c`).
extension NativeUserInterface {
    /// Black (`colorBlack`, `q_math.c`, and `color_black`).
    static let colourBlack = SIMD4<Float>(0, 0, 0, 1)

    /// White (`colorWhite`, `q_math.c`, and `color_white`).
    static let colourWhite = SIMD4<Float>(1, 1, 1, 1)

    /// Red, the colour of the cursor's place when debugging (`colorRed`, `q_math.c`, and `color_red`).
    static let colourRed = SIMD4<Float>(1, 0, 0, 1)

    /// Yellow (`color_yellow`).
    static let colourYellow = SIMD4<Float>(1, 1, 0, 1)

    /// Blue (`color_blue`).
    static let colourBlue = SIMD4<Float>(0, 0, 1, 1)

    /// Light orange (`color_lightOrange`).
    static let colourLightOrange = SIMD4<Float>(1, 0.68, 0, 1)

    /// Orange (`color_orange`).
    static let colourOrange = SIMD4<Float>(1, 0.43, 0, 1)

    /// A quarter of black, for dimming (`color_dim`).
    static let colourDim = SIMD4<Float>(0, 0, 0, 0.25)

    /// The colour of plain menu text (`menu_text_color`).
    static let menuText = SIMD4<Float>(1, 1, 1, 1)

    /// Three quarters of black, over the screen behind a question (`menu_dim_color`).
    static let menuDim = SIMD4<Float>(0, 0, 0, 0.75)

    /// The colour pulsing items pulse in (`pulse_color`).
    static let pulseColour = SIMD4<Float>(1, 1, 1, 1)

    /// The colour of items that take no input: light grey (`text_color_disabled`).
    static let textDisabled = SIMD4<Float>(0.5, 0.5, 0.5, 1)

    /// The colour of items: orange (`text_color_normal`).
    static let textNormal = SIMD4<Float>(1, 0.43, 0, 1)

    /// The colour of the item with the cursor: yellow (`text_color_highlight`).
    static let textHighlight = SIMD4<Float>(1, 1, 0, 1)

    /// The bar behind a scroll list's chosen line: translucent orange (`listbar_color`).
    static let listBar = SIMD4<Float>(1, 0.43, 0, 0.3)

    /// The colour of the status line: white (`text_color_status`).
    static let textStatus = SIMD4<Float>(1, 1, 1, 1)

    /// Returns a rectangle of the layout in the window's pixels (`UI_AdjustFrom640`).
    ///
    /// - Parameters:
    ///   - x: The left, in the layout.
    ///   - y: The top.
    ///   - width: The width.
    ///   - height: The height.
    /// - Returns: The rectangle in pixels, moved right by the bias of a wide window.
    func adjustFrom640(
        x: Float, y: Float, width: Float, height: Float
    ) -> (x: Float, y: Float, width: Float, height: Float) {
        (x * scale + bias, y * scale, width * scale, height * scale)
    }

    /// Draws a picture, named by its shader, over a rectangle of the layout (`UI_DrawNamedPic`).
    ///
    /// - Parameters:
    ///   - x: The left, in the layout.
    ///   - y: The top.
    ///   - width: The width.
    ///   - height: The height.
    ///   - name: The shader's name, loaded first.
    func drawNamedPicture(x: Float, y: Float, width: Float, height: Float, name: String) {
        let shader = services.registerShaderWithoutMipmaps(name)
        let box = adjustFrom640(x: x, y: y, width: width, height: height)
        services.drawStretchPicture(
            x: box.x, y: box.y, width: box.width, height: box.height, textureCoordinates: [0, 0, 1, 1],
            shader: shader)
    }

    /// Draws a picture over a rectangle of the layout, flipped across for a negative width and down for a
    /// negative height (`UI_DrawHandlePic`).
    ///
    /// ```swift
    /// drawHandlePicture(x: Float(cursorX - 16), y: Float(cursorY - 16), width: 32, height: 32, shader: media.cursor)
    /// ```
    ///
    /// - Parameters:
    ///   - x: The left, in the layout.
    ///   - y: The top.
    ///   - width: The width; negative flips the picture.
    ///   - height: The height; negative flips the picture.
    ///   - shader: The picture's shader.
    func drawHandlePicture(x: Float, y: Float, width: Float, height: Float, shader: Int32) {
        let (s0, s1): (Float, Float) = width < 0 ? (1, 0) : (0, 1)
        let (t0, t1): (Float, Float) = height < 0 ? (1, 0) : (0, 1)
        let box = adjustFrom640(x: x, y: y, width: width < 0 ? -width : width, height: height < 0 ? -height : height)
        services.drawStretchPicture(
            x: box.x, y: box.y, width: box.width, height: box.height, textureCoordinates: [s0, t0, s1, t1],
            shader: shader)
    }

    /// Fills a rectangle of the layout with a colour (`UI_FillRect`).
    ///
    /// - Parameters:
    ///   - x: The left, in the layout.
    ///   - y: The top.
    ///   - width: The width.
    ///   - height: The height.
    ///   - colour: The colour.
    func fillRectangle(x: Float, y: Float, width: Float, height: Float, colour: SIMD4<Float>) {
        services.setColour(colour)
        let box = adjustFrom640(x: x, y: y, width: width, height: height)
        services.drawStretchPicture(
            x: box.x, y: box.y, width: box.width, height: box.height, textureCoordinates: [0, 0, 0, 0],
            shader: media.white)
        services.setColour(nil)
    }

    /// Draws the outline of a rectangle of the layout, one pixel wide (`UI_DrawRect`).
    ///
    /// - Parameters:
    ///   - x: The left, in the layout.
    ///   - y: The top.
    ///   - width: The width.
    ///   - height: The height.
    ///   - colour: The colour.
    func drawRectangle(x: Float, y: Float, width: Float, height: Float, colour: SIMD4<Float>) {
        services.setColour(colour)
        let box = adjustFrom640(x: x, y: y, width: width, height: height)
        let edges: [(Float, Float, Float, Float)] = [
            (box.x, box.y, box.width, 1),
            (box.x, box.y, 1, box.height),
            (box.x, box.y + box.height - 1, box.width, 1),
            (box.x + box.width - 1, box.y, 1, box.height),
        ]
        for edge in edges {
            services.drawStretchPicture(
                x: edge.0, y: edge.1, width: edge.2, height: edge.3, textureCoordinates: [0, 0, 0, 0],
                shader: media.white)
        }
        services.setColour(nil)
    }

    /// Draws a black box with a white edge for `lines` lines of `width` big characters (`UI_DrawTextBox`).
    ///
    /// - Parameters:
    ///   - x: The left, in the layout, half a character outside the box.
    ///   - y: The top, half a character outside the box.
    ///   - width: The width in big characters.
    ///   - lines: The number of lines.
    func drawTextBox(x: Int32, y: Int32, width: Int32, lines: Int32) {
        let size = NativeClientGame.bigCharacterSize
        let left = Float(x + size / 2)
        let top = Float(y + size / 2)
        let boxWidth = Float((width + 1) * size)
        let boxHeight = Float((lines + 1) * size)
        fillRectangle(x: left, y: top, width: boxWidth, height: boxHeight, colour: Self.colourBlack)
        drawRectangle(x: left, y: top, width: boxWidth, height: boxHeight, colour: Self.colourWhite)
    }

    /// Returns `true` if the mouse cursor is in a rectangle of the layout, its edges included; otherwise,
    /// `false` (`UI_CursorInRect`).
    ///
    /// - Parameters:
    ///   - x: The left, in the layout.
    ///   - y: The top.
    ///   - width: The width.
    ///   - height: The height.
    /// - Returns: Whether the cursor is in it.
    func isCursorIn(x: Int32, y: Int32, width: Int32, height: Int32) -> Bool {
        !(cursorX < x || cursorY < y || cursorX > x + width || cursorY > y + height)
    }
}
