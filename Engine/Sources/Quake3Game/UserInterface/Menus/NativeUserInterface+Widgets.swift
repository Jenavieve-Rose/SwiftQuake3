// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Measuring the menu items when they are added (the `*_Init` functions of `ui_qmenu.c` and `ui_mfield.c`).
extension NativeUserInterface {
    /// The number of steps in a slider's groove (`SLIDER_RANGE`, `ui_local.h`).
    static let sliderRange: Int32 = 10

    /// The width of a small character, in the layout (`SMALLCHAR_WIDTH`).
    static let smallWidth = NativeClientGame.smallCharacterWidth

    /// The height of a small character (`SMALLCHAR_HEIGHT`).
    static let smallHeight = NativeClientGame.smallCharacterHeight

    /// The width and height of a big character (`BIGCHAR_WIDTH`, `BIGCHAR_HEIGHT`).
    static let bigSize = NativeClientGame.bigCharacterSize

    /// Sets an item's bounds, and anything else its type sets when it is added (the switch of `Menu_AddItem`).
    ///
    /// - Parameter item: The item.
    func initialiseItem(_ item: inout MenuItem) {
        let nameLength = Int32(item.name?.gameBytes.count ?? 0)
        switch item.type {
        case .action:
            item.left = item.x
            item.right = item.x + nameLength * Self.bigSize
            item.top = item.y
            item.bottom = item.y + Self.bigSize
        case .field:
            item.field.clear()
            let size: (Int32, Int32) =
                item.flags.contains(.smallFont) ? (Self.smallWidth, Self.smallHeight) : (Self.bigSize, Self.bigSize)
            let labelWidth = item.name == nil ? 0 : (nameLength + 1) * size.0
            item.left = item.x - labelWidth
            item.top = item.y
            item.right = item.x + size.0 + item.field.widthInCharacters * size.0
            item.bottom = item.y + size.1
        case .spinControl:
            item.left = item.x - Self.smallWidth - nameLength * Self.smallWidth
            item.list.count = Int32(item.list.names.count)
            let widest = item.list.names.map { Int32($0.gameBytes.count) }.max() ?? 0
            item.top = item.y
            item.right = item.x + (widest + 1) * Self.smallWidth
            item.bottom = item.y + Self.smallHeight
        case .radioButton:
            item.left = item.x - (nameLength + 1) * Self.smallWidth
            item.right = item.x + 6 * Self.smallWidth
            item.top = item.y
            item.bottom = item.y + Self.smallHeight
        case .slider:
            item.left = item.x - (nameLength + 1) * Self.smallWidth
            item.right = item.x + (Self.sliderRange + 2 + 1) * Self.smallWidth
            item.top = item.y
            item.bottom = item.y + Self.smallHeight
        case .bitmap:
            initialiseBitmap(&item)
        case .text, .bannerText:
            item.flags.insert(.inactive)
        case .scrollList:
            initialiseScrollList(&item)
        case .proportionalText:
            let sizeScale = Self.proportionalSizeScale(item.text.style)
            var x = item.x
            let width = Int32(
                truncating: Float(NativeClientGame.proportionalWidth(item.text.string ?? "")) * sizeScale)
            let height = Int32(truncating: Float(NativeClientGame.proportionalHeight) * sizeScale)
            if item.flags.contains(.rightJustify) {
                x -= width
            } else if item.flags.contains(.centreJustify) {
                x -= width / 2
            }
            let gap = Float(NativeClientGame.proportionalGap) * sizeScale
            item.left = Int32(truncating: Float(x) - gap)
            item.right = Int32(truncating: Float(x + width) + gap)
            item.top = item.y
            item.bottom = item.y + height
        }
    }

    /// Sets a bitmap's bounds from its size and justification and forgets its shaders (`Bitmap_Init`).
    ///
    /// - Parameter item: The bitmap.
    private func initialiseBitmap(_ item: inout MenuItem) {
        var x = item.x
        let width = abs(item.bitmap.width)
        let height = abs(item.bitmap.height)
        if item.flags.contains(.rightJustify) {
            x -= width
        } else if item.flags.contains(.centreJustify) {
            x -= width / 2
        }
        item.left = x
        item.right = x + width
        item.top = item.y
        item.bottom = item.y + height
        item.bitmap.shader = 0
        item.bitmap.focusShader = 0
    }

    /// Chooses a scroll list's first line, fills in its columns' defaults and sets its bounds
    /// (`ScrollList_Init`).
    ///
    /// - Parameter item: The scroll list.
    private func initialiseScrollList(_ item: inout MenuItem) {
        item.list.oldValue = 0
        item.value = 0
        item.list.top = 0
        if item.list.columns == 0 {
            item.list.columns = 1
            item.list.separation = 0
        } else if item.list.separation == 0 {
            item.list.separation = 3
        }
        let width = Self.scrollListWidth(item.list)
        item.left = item.x
        item.top = item.y
        item.right = item.x + width
        item.bottom = item.y + item.list.height * Self.smallHeight
        if item.flags.contains(.centreJustify) {
            item.left -= width / 2
            item.right -= width / 2
        }
    }

    /// Returns the width of a scroll list's columns and the spaces between them, in the layout.
    ///
    /// - Parameter list: The list.
    /// - Returns: The width.
    static func scrollListWidth(_ list: MenuList) -> Int32 {
        ((list.width + list.separation) * list.columns - list.separation) * smallWidth
    }
}
