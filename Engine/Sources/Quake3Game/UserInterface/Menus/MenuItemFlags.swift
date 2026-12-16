// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// How a menu item looks and behaves: the `QMF_*` flags of `ui_local.h`.
///
/// A menu sets them when it builds its items and changes them as the player moves; the framework sets and
/// clears ``hasMouseFocus`` itself. The raw value is id's bits.
///
/// ```swift
/// item.flags = [.pulseIfFocus, .centreJustify]
/// if item.flags.contains(.grayed) { return }
/// ```
struct MenuItemFlags: OptionSet, Sendable {
    /// The flags as id's bits.
    let rawValue: UInt32

    /// The item blinks (`QMF_BLINK`).
    static let blink = MenuItemFlags(rawValue: 0x0000_0001)

    /// The item's text is small (`QMF_SMALLFONT`).
    static let smallFont = MenuItemFlags(rawValue: 0x0000_0002)

    /// The item starts at its position (`QMF_LEFT_JUSTIFY`).
    static let leftJustify = MenuItemFlags(rawValue: 0x0000_0004)

    /// The item is centred on its position (`QMF_CENTER_JUSTIFY`).
    static let centreJustify = MenuItemFlags(rawValue: 0x0000_0008)

    /// The item ends at its position (`QMF_RIGHT_JUSTIFY`).
    static let rightJustify = MenuItemFlags(rawValue: 0x0000_0010)

    /// An edit field takes only digits (`QMF_NUMBERSONLY`).
    static let numbersOnly = MenuItemFlags(rawValue: 0x0000_0020)

    /// A bitmap always draws its focus picture (`QMF_HIGHLIGHT`).
    static let highlight = MenuItemFlags(rawValue: 0x0000_0040)

    /// The item is drawn steadily highlighted while it has the cursor (`QMF_HIGHLIGHT_IF_FOCUS`).
    static let highlightIfFocus = MenuItemFlags(rawValue: 0x0000_0080)

    /// The item pulses while it has the cursor (`QMF_PULSEIFFOCUS`).
    static let pulseIfFocus = MenuItemFlags(rawValue: 0x0000_0100)

    /// The mouse is over the item; the framework keeps it (`QMF_HASMOUSEFOCUS`).
    static let hasMouseFocus = MenuItemFlags(rawValue: 0x0000_0200)

    /// A radio button shows no "on" or "off" (`QMF_NOONOFFTEXT`).
    static let noOnOffText = MenuItemFlags(rawValue: 0x0000_0400)

    /// The keyboard's cursor skips the item; only the mouse reaches it (`QMF_MOUSEONLY`).
    static let mouseOnly = MenuItemFlags(rawValue: 0x0000_0800)

    /// The item is not drawn (`QMF_HIDDEN`).
    static let hidden = MenuItemFlags(rawValue: 0x0000_1000)

    /// The item is drawn grey and takes no input (`QMF_GRAYED`).
    static let grayed = MenuItemFlags(rawValue: 0x0000_2000)

    /// The item takes no input (`QMF_INACTIVE`).
    static let inactive = MenuItemFlags(rawValue: 0x0000_4000)

    /// Adding the item to its menu leaves its bounds as the menu set them (`QMF_NODEFAULTINIT`).
    static let noDefaultInitialisation = MenuItemFlags(rawValue: 0x0000_8000)

    /// The menu draws the item itself (`QMF_OWNERDRAW`).
    static let ownerDraw = MenuItemFlags(rawValue: 0x0001_0000)

    /// A bitmap pulses whether or not it has the cursor (`QMF_PULSE`).
    static let pulse = MenuItemFlags(rawValue: 0x0002_0000)

    /// An edit field makes letters lower case (`QMF_LOWERCASE`).
    static let lowerCase = MenuItemFlags(rawValue: 0x0004_0000)

    /// An edit field makes letters upper case (`QMF_UPPERCASE`).
    static let upperCase = MenuItemFlags(rawValue: 0x0008_0000)

    /// Activating the item makes no sound (`QMF_SILENT`).
    static let silent = MenuItemFlags(rawValue: 0x0010_0000)
}

/// The kind of a menu item: the `MTYPE_*` numbers of `ui_local.h`.
///
/// It chooses how ``NativeUserInterface/addItem(_:to:)`` measures the item, how the framework draws it and which
/// keys it takes. The raw value is id's number, which `Menu_Init`'s error names.
///
/// ```swift
/// var item = MenuItem(type: .proportionalText, x: 320, y: 168)
/// ```
enum MenuItemType: Int32, Sendable {
    /// A slider between two numbers (`MTYPE_SLIDER`).
    case slider = 1

    /// Text that does something when chosen (`MTYPE_ACTION`).
    case action = 2

    /// A value chosen from a list with the arrow keys (`MTYPE_SPINCONTROL`).
    case spinControl = 3

    /// A line of text the player types (`MTYPE_FIELD`).
    case field = 4

    /// A switch, on or off (`MTYPE_RADIOBUTTON`).
    case radioButton = 5

    /// A picture, with another while it has the cursor (`MTYPE_BITMAP`).
    case bitmap = 6

    /// Fixed-width text that takes no input (`MTYPE_TEXT`).
    case text = 7

    /// A list with a highlighted line, in one or more columns (`MTYPE_SCROLLLIST`).
    case scrollList = 8

    /// Text in the proportional font (`MTYPE_PTEXT`).
    case proportionalText = 9

    /// Text in the banner font that takes no input (`MTYPE_BTEXT`).
    case bannerText = 10
}

/// What happened to a menu item, as its callback is told: the `QM_*` notifications of `ui_local.h`.
///
/// ```swift
/// try runCallback(callback, menu: menu, item: index, event: .activated)
/// ```
enum MenuEvent: Int32, Sendable {
    /// The item took the cursor (`QM_GOTFOCUS`).
    case gotFocus = 1

    /// The item lost the cursor (`QM_LOSTFOCUS`).
    case lostFocus = 2

    /// The item was chosen, or its value changed (`QM_ACTIVATED`).
    case activated = 3
}
