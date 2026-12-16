// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A line of text the player edits in a menu, with its cursor and scroll (`mfield_t` and the `MField_*`
/// functions of `ui_mfield.c`).
///
/// The text is game bytes, as id's 256-byte buffer holds them; ``text`` reads it as game text. Keys that edit
/// come through ``keyDown(_:services:)`` and typed characters through ``type(_:services:)``; both read the
/// client's insert mode, and pasting reads its clipboard.
///
/// ```swift
/// item.field = MenuField(widthInCharacters: 20, maximumCharacters: 32)
/// item.field.text = "ArenaMaster"
/// ```
struct MenuField {
    /// The bytes of the text, without the terminating zero (`buffer`).
    var bytes: [UInt8] = []

    /// Where the next character goes, from 0 to the text's length (`cursor`).
    var cursor: Int32 = 0

    /// The first character shown (`scroll`).
    var scroll: Int32 = 0

    /// The number of characters shown (`widthInChars`).
    var widthInCharacters: Int32 = 0

    /// The most characters the text may have; 0 is the buffer's limit (`maxchars`).
    var maximumCharacters: Int32 = 0

    /// The size of the field's buffer, its terminating zero included (`MAX_EDIT_LINE`).
    static let capacity: Int32 = 256

    /// The text, as game text.
    var text: String {
        get { String(gameBytes: bytes) }
        set { bytes = Array(newValue.gameBytes.prefix(Int(Self.capacity) - 1)) }
    }

    /// The text's length in bytes (`strlen( edit->buffer )`).
    var length: Int32 { Int32(bytes.count) }

    /// Empties the field and moves its cursor home (`MField_Clear`).
    mutating func clear() {
        bytes = []
        cursor = 0
        scroll = 0
    }

    /// Types each character on the clipboard, as if typed (`MField_Paste`).
    ///
    /// - Parameter services: The client, whose clipboard is read; id reads at most 63 bytes of it.
    mutating func paste(services: any UserInterfaceServices) {
        for byte in services.clipboard().gameBytes.prefix(63) {
            type(Int32(Int8(bitPattern: byte)), services: services)
        }
    }

    /// Handles a key that edits rather than types: delete, the arrows, home, end and insert
    /// (`MField_KeyDownEvent`).
    ///
    /// Shift and insert paste; control and `a` or `e` go home or to the end.
    ///
    /// - Parameters:
    ///   - key: The key's number.
    ///   - services: The client, whose keys, insert mode and clipboard are read.
    mutating func keyDown(_ key: Int32, services: any UserInterfaceServices) {
        let insertKeys = [KeyNumber.insert, KeyNumber.keypadInsert]
        if insertKeys.contains(key), services.isKeyDown(KeyNumber.shift) {
            paste(services: services)
            return
        }
        let length = self.length
        if key == KeyNumber.delete || key == KeyNumber.keypadDelete {
            if cursor < length { bytes.remove(at: Int(cursor)) }
            return
        }
        if key == KeyNumber.rightArrow || key == KeyNumber.keypadRightArrow {
            if cursor < length { cursor += 1 }
            if cursor >= scroll + widthInCharacters, cursor <= length { scroll += 1 }
            return
        }
        if key == KeyNumber.leftArrow || key == KeyNumber.keypadLeftArrow {
            if cursor > 0 { cursor -= 1 }
            if cursor < scroll { scroll -= 1 }
            return
        }
        let lowered = KeyNumber.lowercased(key)
        if key == KeyNumber.home || key == KeyNumber.keypadHome
            || (lowered == Int32(UInt8(ascii: "a")) && services.isKeyDown(KeyNumber.control))
        {
            cursor = 0
            scroll = 0
            return
        }
        if key == KeyNumber.end || key == KeyNumber.keypadEnd
            || (lowered == Int32(UInt8(ascii: "e")) && services.isKeyDown(KeyNumber.control))
        {
            cursor = length
            scroll = max(length - widthInCharacters + 1, 0)
            return
        }
        if insertKeys.contains(key) {
            services.isOverstriking.toggle()
        }
    }

    /// Types a character, or handles one of the control characters that edit (`MField_CharEvent`).
    ///
    /// Control and `v` pastes, `c` clears, `h` deletes back, `a` goes home and `e` to the end; other characters
    /// below a space are ignored. In id's naming the client's overstrike mode is the insert mode, so when it is
    /// off a character replaces the one at the cursor.
    ///
    /// - Parameters:
    ///   - character: The character, as id's signed `char` passes it.
    ///   - services: The client, whose insert mode and clipboard are read.
    mutating func type(_ character: Int32, services: any UserInterfaceServices) {
        func control(_ letter: Character) -> Int32 { Int32(letter.asciiValue ?? 0) - 96 }
        if character == control("v") {
            paste(services: services)
            return
        }
        if character == control("c") {
            clear()
            return
        }
        let length = self.length
        if character == control("h") {
            if cursor > 0 {
                bytes.remove(at: Int(cursor) - 1)
                cursor -= 1
                if cursor < scroll { scroll -= 1 }
            }
            return
        }
        if character == control("a") {
            cursor = 0
            scroll = 0
            return
        }
        if character == control("e") {
            cursor = length
            scroll = max(cursor - widthInCharacters + 1, 0)
            return
        }
        if character < 32 { return }
        let isLimited = maximumCharacters != 0
        if !services.isOverstriking {
            if cursor == Self.capacity - 1 || (isLimited && cursor >= maximumCharacters) { return }
        } else {
            if length == Self.capacity - 1 || (isLimited && length >= maximumCharacters) { return }
            bytes.insert(0, at: Int(cursor))
        }
        let byte = UInt8(truncatingIfNeeded: character)
        if Int(cursor) < bytes.count { bytes[Int(cursor)] = byte } else { bytes.append(byte) }
        if !isLimited || cursor < maximumCharacters - 1 { cursor += 1 }
        if cursor >= widthInCharacters { scroll += 1 }
        // id ends the text after a character typed at its end; the append above already did.
    }
}
