// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Drawing the menu items (the `*_Draw` functions of `ui_qmenu.c` and `ui_mfield.c`).
extension NativeUserInterface {
    /// The grey of a grey bitmap (`colorMdGrey`, `q_math.c`).
    static let colourMediumGrey = SIMD4<Float>(0.5, 0.5, 0.5, 1)

    /// The character of the blinking arrow before the item with the cursor.
    static let cursorCharacter: Int32 = 13

    /// Draws fixed-width text with its label before it (`Text_Draw`).
    ///
    /// - Parameter item: The item.
    func drawText(_ item: MenuItem) {
        let text = Array(((item.name ?? "") + (item.text.string ?? "")).gameBytes.prefix(511))
        let colour = item.flags.contains(.grayed) ? Self.textDisabled : item.text.colour
        drawString(x: item.x, y: item.y, text: String(gameBytes: text), style: item.text.style, colour: colour)
    }

    /// Draws text in the banner font (`BText_Draw`).
    ///
    /// - Parameter item: The item.
    func drawBannerText(_ item: MenuItem) {
        let colour = item.flags.contains(.grayed) ? Self.textDisabled : item.text.colour
        drawBannerString(x: item.x, y: item.y, text: item.text.string ?? "", style: item.text.style, colour: colour)
    }

    /// Draws text in the proportional font, pulsing with the cursor or dimmed without it if it asks
    /// (`PText_Draw`).
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - hasFocus: Whether it has the cursor.
    func drawProportionalText(_ item: MenuItem, hasFocus: Bool) {
        let colour = item.flags.contains(.grayed) ? Self.textDisabled : item.text.colour
        var style = item.text.style
        if item.flags.contains(.pulseIfFocus) {
            style.insert(hasFocus ? .pulse : .inverse)
        }
        drawProportionalString(x: item.x, y: item.y, text: item.text.string ?? "", style: style, colour: colour)
    }

    /// Draws a bitmap, loading its shaders the first time, with its focus picture pulsing or steady when it
    /// asks (`Bitmap_Draw`).
    ///
    /// - Parameters:
    ///   - menu: The menu.
    ///   - index: The item's place.
    ///   - hasFocus: Whether it has the cursor.
    mutating func drawBitmap(menu: MenuIdentifier, index: Int, hasFocus: Bool) {
        guard var item = item(menu, index) else { return }
        var x = Float(item.x)
        let y = Float(item.y)
        let width = Float(item.bitmap.width)
        let height = Float(item.bitmap.height)
        if item.flags.contains(.rightJustify) {
            x -= width
        } else if item.flags.contains(.centreJustify) {
            x -= width / 2
        }
        if let name = item.name, item.bitmap.shader == 0 {
            item.bitmap.shader = services.registerShaderWithoutMipmaps(name)
            if item.bitmap.shader == 0, let errorPicture = item.bitmap.errorPicture {
                item.bitmap.shader = services.registerShaderWithoutMipmaps(errorPicture)
            }
        }
        if let focusPicture = item.bitmap.focusPicture, item.bitmap.focusShader == 0 {
            item.bitmap.focusShader = services.registerShaderWithoutMipmaps(focusPicture)
        }
        store(item, in: menu, at: index)
        let bitmap = item.bitmap
        if item.flags.contains(.grayed) {
            if bitmap.shader != 0 {
                services.setColour(Self.colourMediumGrey)
                drawHandlePicture(x: x, y: y, width: width, height: height, shader: bitmap.shader)
                services.setColour(nil)
            }
            return
        }
        if bitmap.shader != 0 {
            drawHandlePicture(x: x, y: y, width: width, height: height, shader: bitmap.shader)
        }
        if !item.flags.isDisjoint(with: [.pulse, .pulseIfFocus]), hasFocus {
            var colour = bitmap.focusColour ?? Self.pulseColour
            colour.w = 0.5 + 0.5 * GameMath.sine(Float(realTime / Self.pulseDivisor))
            services.setColour(colour)
            drawHandlePicture(x: x, y: y, width: width, height: height, shader: bitmap.focusShader)
            services.setColour(nil)
        } else if item.flags.contains(.highlight) || (item.flags.contains(.highlightIfFocus) && hasFocus) {
            if let focusColour = bitmap.focusColour {
                services.setColour(focusColour)
                drawHandlePicture(x: x, y: y, width: width, height: height, shader: bitmap.focusShader)
                services.setColour(nil)
            } else {
                drawHandlePicture(x: x, y: y, width: width, height: height, shader: bitmap.focusShader)
            }
        }
    }

    /// Draws text that does something when chosen, with a blinking arrow while it has the cursor
    /// (`Action_Draw`).
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - hasFocus: Whether it has the cursor.
    func drawAction(_ item: MenuItem, hasFocus: Bool) {
        var style: TextStyle = []
        var colour = Self.menuText
        if item.flags.contains(.grayed) {
            colour = Self.textDisabled
        } else if item.flags.contains(.pulseIfFocus), hasFocus {
            colour = Self.textHighlight
            style = .pulse
        } else if item.flags.contains(.highlightIfFocus), hasFocus {
            colour = Self.textHighlight
        } else if item.flags.contains(.blink) {
            style = .blink
            colour = Self.textHighlight
        }
        if let name = item.name {
            drawString(x: item.x, y: item.y, text: name, style: style, colour: colour)
        }
        if hasFocus {
            drawCharacter(
                x: item.x - Self.bigSize, y: item.y, character: Self.cursorCharacter, style: .blink, colour: colour)
        }
    }

    /// Returns the colour and style of a small-font widget: grey, pulsing yellow with the cursor, or orange.
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - hasFocus: Whether it has the cursor.
    /// - Returns: The colour, and the style with ``TextStyle/smallFont`` and, with the cursor,
    ///   ``TextStyle/pulse``.
    private func smallWidgetLook(_ item: MenuItem, hasFocus: Bool) -> (colour: SIMD4<Float>, style: TextStyle) {
        if item.flags.contains(.grayed) { return (Self.textDisabled, .smallFont) }
        if hasFocus { return (Self.textHighlight, [.smallFont, .pulse]) }
        return (Self.textNormal, .smallFont)
    }

    /// Draws the bar behind the item with the cursor and the blinking arrow at its place.
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - style: The style of the arrow besides centring and blinking.
    ///   - colour: The arrow's colour.
    private func drawFocusBar(_ item: MenuItem, style: TextStyle, colour: SIMD4<Float>) {
        fillRectangle(
            x: Float(item.left), y: Float(item.top), width: Float(item.right - item.left + 1),
            height: Float(item.bottom - item.top + 1), colour: Self.listBar)
        drawCharacter(
            x: item.x, y: item.y, character: Self.cursorCharacter, style: style.union([.centre, .blink]),
            colour: colour)
    }

    /// Draws a switch with its label and "on" or "off" (`RadioButton_Draw`).
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - hasFocus: Whether it has the cursor.
    func drawRadioButton(_ item: MenuItem, hasFocus: Bool) {
        let look = smallWidgetLook(item, hasFocus: hasFocus)
        if hasFocus { drawFocusBar(item, style: .smallFont, colour: look.colour) }
        if let name = item.name {
            drawString(
                x: item.x - Self.smallWidth, y: item.y, text: name, style: [.right, .smallFont], colour: look.colour)
        }
        let isOn = item.value != 0
        drawHandlePicture(
            x: Float(item.x + Self.smallWidth), y: Float(item.y + 2), width: 16, height: 16,
            shader: isOn ? media.radioOn : media.radioOff)
        drawString(
            x: item.x + Self.smallWidth + 16, y: item.y, text: isOn ? "on" : "off", style: look.style,
            colour: look.colour)
    }

    /// Draws a slider: its label, its groove picture tinted like the label, and its thumb, keeping where the
    /// thumb is (`Slider_Draw`, the version `ui_qmenu.c` compiles).
    ///
    /// - Parameters:
    ///   - menu: The menu.
    ///   - index: The item's place.
    ///   - hasFocus: Whether it has the cursor.
    mutating func drawSlider(menu: MenuIdentifier, index: Int, hasFocus: Bool) {
        guard var item = item(menu, index) else { return }
        let look = smallWidgetLook(item, hasFocus: hasFocus)
        let x = item.x
        let y = item.y
        drawString(
            x: x - Self.smallWidth, y: y, text: item.name ?? "", style: look.style.union(.right), colour: look.colour)
        services.setColour(look.colour)
        drawHandlePicture(x: Float(x + Self.smallWidth), y: Float(y), width: 96, height: 16, shader: media.sliderBar)
        services.setColour(nil)
        let slider = item.slider
        if slider.maximum > slider.minimum {
            let range = (slider.value - slider.minimum) / (slider.maximum - slider.minimum)
            item.slider.range = range < 0 ? 0 : (range > 1 ? 1 : range)
        } else {
            item.slider.range = 0
        }
        store(item, in: menu, at: index)
        let button = look.style.contains(.pulse) ? media.sliderButtonFocused : media.sliderButton
        let thumb = Float(x + 2 * Self.smallWidth) + Float((Self.sliderRange - 1) * Self.smallWidth) * item.slider.range
        drawHandlePicture(
            x: Float(Int32(truncating: thumb) - 2), y: Float(y - 2), width: 12, height: 20, shader: button)
    }

    /// Draws a spin control: its label and its chosen line (`SpinControl_Draw`).
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - hasFocus: Whether it has the cursor.
    func drawSpinControl(_ item: MenuItem, hasFocus: Bool) {
        var colour = Self.textNormal
        var style: TextStyle = .smallFont
        if item.flags.contains(.grayed) {
            colour = Self.textDisabled
        } else if hasFocus {
            colour = Self.textHighlight
            style.insert(.pulse)
        } else if item.flags.contains(.blink) {
            colour = Self.textHighlight
            style.insert(.blink)
        }
        if hasFocus { drawFocusBar(item, style: .smallFont, colour: colour) }
        if let name = item.name {
            drawString(x: item.x - Self.smallWidth, y: item.y, text: name, style: style.union(.right), colour: colour)
        }
        if item.list.names.indices.contains(Int(item.value)) {
            drawString(
                x: item.x + Self.smallWidth, y: item.y, text: item.list.names[Int(item.value)], style: style,
                colour: colour)
        }
    }

    /// Draws the lines a scroll list shows, column by column, the chosen one over a bar (`ScrollList_Draw`).
    ///
    /// - Parameters:
    ///   - item: The item.
    ///   - hasFocus: Whether it has the cursor.
    func drawScrollList(_ item: MenuItem, hasFocus: Bool) {
        let list = item.list
        let isCentred = item.flags.contains(.centreJustify)
        var x = item.x
        for column in 0..<max(list.columns, 0) {
            var y = item.y
            let base = list.top + column * list.height
            for line in base..<max(base + list.height, base) {
                if line >= list.count { break }
                var colour = Self.textNormal
                var style: TextStyle = .smallFont
                if line == item.value {
                    var left = x - 2
                    if isCentred { left -= list.width * Self.smallWidth / 2 + 1 }
                    fillRectangle(
                        x: Float(left), y: Float(y), width: Float(list.width * Self.smallWidth),
                        height: Float(Self.smallHeight + 2), colour: Self.listBar)
                    colour = Self.textHighlight
                    if hasFocus { style.insert(.pulse) }
                }
                if isCentred { style.insert(.centre) }
                if list.names.indices.contains(Int(line)) {
                    drawString(x: x, y: y, text: list.names[Int(line)], style: style, colour: colour)
                }
                y += Self.smallHeight
            }
            x += (list.width + list.separation) * Self.smallWidth
        }
    }
}
