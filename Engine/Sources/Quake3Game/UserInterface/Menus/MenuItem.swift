// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// One item of a menu: what `menucommon_s` and the widget structures of `ui_local.h` hold.
///
/// A menu makes its items with a ``type``, a place and flags, fills the part its type uses, then adds each to
/// its ``MenuFramework`` with ``NativeUserInterface/addItem(_:to:)``, which measures it and gives it its
/// ``position``. id's widgets are separate C structures that begin with `menucommon_s`; here every item has
/// every widget's part, and its type says which it uses:
///
/// - ``value`` is the `curvalue` of radio buttons, spin controls and scroll lists;
/// - ``list`` is the rest of a spin control's or scroll list's `menulist_s`;
/// - ``slider``, ``field``, ``bitmap`` and ``text`` are the other widgets' parts.
///
/// The functions id points to (`callback`, `statusbar`, `ownerdraw`) are named by enumerations that the menus'
/// chunks add cases to; ``NativeUserInterface`` runs them by switching over the case.
///
/// ```swift
/// var item = MenuItem(type: .proportionalText, x: 320, y: 168)
/// item.text = MenuText(string: "SINGLE PLAYER", style: .centre, colour: NativeUserInterface.textNormal)
/// item.flags = [.centreJustify, .pulseIfFocus]
/// try addItem(item, to: .main)
/// ```
struct MenuItem {
    /// The item's kind (`type`).
    var type: MenuItemType

    /// The item's label, or a bitmap's picture; `nil` when it has none (`name`).
    var name: String?

    /// The number the menu's callback tells the item by (`id`).
    var identifier: Int32 = 0

    /// The item's place across, in the 640 by 480 layout (`x`).
    var x: Int32

    /// The item's place down (`y`).
    var y: Int32

    /// The left of the rectangle the mouse finds the item in (`left`).
    var left: Int32 = 0

    /// The top of that rectangle (`top`).
    var top: Int32 = 0

    /// The right of that rectangle (`right`).
    var right: Int32 = 0

    /// The bottom of that rectangle (`bottom`).
    var bottom: Int32 = 0

    /// The item's place in its menu's items, set when it is added (`menuPosition`).
    var position = 0

    /// How the item looks and behaves (`flags`).
    var flags: MenuItemFlags = []

    /// What runs when the item gains or loses the cursor or is chosen, or `nil` (`callback`).
    var callback: MenuCallback?

    /// What draws the menu's status line while the item has the cursor, or `nil` (`statusbar`).
    var statusBar: MenuStatusBar?

    /// What draws the item in place of its type's drawing, or `nil` (`ownerdraw`).
    var ownerDraw: MenuOwnerDraw?

    /// The chosen line of a radio button (0 off, 1 on), spin control or scroll list (`curvalue`).
    var value: Int32 = 0

    /// The rest of a spin control or scroll list.
    var list = MenuList()

    /// A slider's range and value.
    var slider = MenuSlider()

    /// An edit field's text and cursor.
    var field = MenuField()

    /// A bitmap's pictures and size.
    var bitmap = MenuBitmap()

    /// The text of a text, proportional text or banner item.
    var text = MenuText()

    /// Creates an item of a kind at a place.
    ///
    /// - Parameters:
    ///   - type: The item's kind.
    ///   - name: Its label, or a bitmap's picture.
    ///   - x: Its place across, in the layout.
    ///   - y: Its place down.
    init(type: MenuItemType, name: String? = nil, x: Int32, y: Int32) {
        self.type = type
        self.name = name
        self.x = x
        self.y = y
    }
}

/// The part of a spin control or scroll list that is not its chosen line (`menulist_s`, `ui_local.h`).
///
/// ```swift
/// item.list = MenuList(names: ["Low", "Medium", "High"])
/// ```
struct MenuList {
    /// The line chosen before the last change (`oldvalue`).
    var oldValue: Int32 = 0

    /// The number of lines; a spin control counts ``names`` when it is added (`numitems`).
    var count: Int32 = 0

    /// The first line a scroll list shows (`top`).
    var top: Int32 = 0

    /// The lines' text (`itemnames`).
    var names: [String] = []

    /// A scroll list's column width, in small characters (`width`).
    var width: Int32 = 0

    /// A scroll list's height, in lines (`height`).
    var height: Int32 = 0

    /// A scroll list's number of columns; 0 is one (`columns`).
    var columns: Int32 = 0

    /// The space between a scroll list's columns, in small characters; 0 is three (`seperation`).
    var separation: Int32 = 0
}

/// A slider's range and value (`menuslider_s`, `ui_local.h`).
///
/// ```swift
/// item.slider = MenuSlider(minimum: 2, maximum: 30, value: 5)
/// ```
struct MenuSlider {
    /// The smallest value (`minvalue`).
    var minimum: Float = 0

    /// The largest value (`maxvalue`).
    var maximum: Float = 0

    /// The value (`curvalue`).
    var value: Float = 0

    /// Where the thumb was last drawn, from 0 to 1 (`range`).
    var range: Float = 0
}

/// A bitmap's pictures and size (`menubitmap_s`, `ui_local.h`).
///
/// The picture's path is the item's ``MenuItem/name``; the shaders are loaded the first time it is drawn.
///
/// ```swift
/// item.bitmap = MenuBitmap(focusPicture: "menu/art/back_1", width: 128, height: 64)
/// ```
struct MenuBitmap {
    /// The picture drawn over it while it has the cursor, or `nil` (`focuspic`).
    var focusPicture: String?

    /// The picture drawn when the item's own is missing, or `nil` (`errorpic`).
    var errorPicture: String?

    /// The picture's shader, 0 until it is drawn (`shader`).
    var shader: Int32 = 0

    /// The focus picture's shader, 0 until it is drawn (`focusshader`).
    var focusShader: Int32 = 0

    /// The width in the layout; negative flips the picture across (`width`).
    var width: Int32 = 0

    /// The height; negative flips the picture down (`height`).
    var height: Int32 = 0

    /// The colour of the focus picture, or `nil` for the pulse's white (`focuscolor`).
    var focusColour: SIMD4<Float>?
}

/// The text of a text, proportional text or banner item (`menutext_s`, `ui_local.h`).
///
/// ```swift
/// item.text = MenuText(string: "BACK", style: .centre, colour: NativeUserInterface.textNormal)
/// ```
struct MenuText {
    /// The text, or `nil`; a text item draws its label before it (`string`).
    var string: String?

    /// How the text is drawn: its alignment, size and effects (`style`).
    var style: TextStyle = []

    /// The colour (`color`).
    var colour = SIMD4<Float>(1, 1, 1, 1)
}
