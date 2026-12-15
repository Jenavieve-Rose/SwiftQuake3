// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A line of text being edited, in the console, the chat or a menu (`field_t`, `qcommon.h`).
///
/// Characters come in through ``type(_:isOverstriking:)`` and editing keys through ``press(_:modifiers:)``.
/// The clipboard and the overstrike mode belong to the whole game, so a field asks for them with a
/// ``Request``. When the text is wider than the field, ``scroll`` says where the visible part starts.
///
/// ```swift
/// var field = EditField(visibleWidth: 78)
/// for byte in "/map q3dm1".gameBytes { _ = field.type(byte, isOverstriking: false) }
/// _ = field.press(.home, modifiers: [])
/// field.cursor  // 0
/// ```
public struct EditField: Equatable, Sendable {
    /// What a field needs its owner to do.
    public enum Request: Equatable, Sendable {
        /// Pass the clipboard's text to ``EditField/paste(_:isOverstriking:)``.
        case paste

        /// Switch between inserting and overstriking.
        case toggleOverstrike
    }

    /// The most bytes a field holds (`MAX_EDIT_LINE`, `qcommon.h`, less the terminating zero).
    public static let maximumLength = 255

    /// The text's bytes.
    private var bytes: [UInt8] = []

    /// The position of the cursor, in bytes.
    public private(set) var cursor = 0

    /// The position of the first visible byte.
    public private(set) var scroll = 0

    /// The number of characters the field has room to show.
    public var visibleWidth: Int

    /// Creates an empty field.
    ///
    /// - Parameter visibleWidth: The number of characters there is room to show.
    public init(visibleWidth: Int) { self.visibleWidth = visibleWidth }

    /// The text.
    ///
    /// - Complexity: O(*n*), where *n* is the length of the text.
    public var text: String { String(gameBytes: bytes) }

    /// Empties the field (`Field_Clear`, `common.c`).
    ///
    /// ```swift
    /// field.clear()
    /// ```
    public mutating func clear() {
        bytes = []
        cursor = 0
        scroll = 0
    }

    /// Types a character, or does what a control character stands for (`Field_CharEvent`, `cl_keys.c`).
    ///
    /// Ctrl-A goes to the start, ctrl-E to the end, ctrl-H deletes backwards, ctrl-C clears and ctrl-V pastes.
    ///
    /// ```swift
    /// if field.type(byte, isOverstriking: false) == .paste { field.paste(clipboard, isOverstriking: false) }
    /// ```
    ///
    /// - Parameters:
    ///   - byte: The character. Other control characters are ignored.
    ///   - isOverstriking: `true` to replace the character under the cursor; `false` to insert before it.
    /// - Returns: What the owner has to do, or `nil` for nothing.
    public mutating func type(_ byte: UInt8, isOverstriking: Bool) -> Request? {
        switch byte {
        case Self.control("v"): return .paste
        case Self.control("c"): clear()
        case Self.control("h"): deleteBackwards()
        case Self.control("a"):
            cursor = 0
            scroll = 0
        case Self.control("e"):
            cursor = bytes.count
            // id lets this go below zero on a short line, and draws from before the text.
            scroll = max(0, cursor - visibleWidth)
        case 0..<32: break
        default: enter(byte, isOverstriking: isOverstriking)
        }
        return nil
    }

    /// Does what an editing key stands for (`Field_KeyDownEvent`, `cl_keys.c`).
    ///
    /// ```swift
    /// _ = field.press(.leftArrow, modifiers: [])
    /// ```
    ///
    /// - Parameters:
    ///   - key: The key. One that doesn't edit is ignored.
    ///   - modifiers: The modifier keys that are down.
    /// - Returns: What the owner has to do, or `nil` for nothing.
    public mutating func press(_ key: KeyCode, modifiers: KeyModifiers) -> Request? {
        let controlLetter = modifiers.contains(.control) ? key.rawValue.lowercasedASCII : 0
        switch key {
        case .insert where modifiers.contains(.shift),
            .keypadInsert where modifiers.contains(.shift):
            return .paste
        case .insert: return .toggleOverstrike
        case .delete: if cursor < bytes.count { bytes.remove(at: cursor) }
        case .rightArrow:
            cursor = min(cursor + 1, bytes.count)
            if cursor >= scroll + visibleWidth { scroll += 1 }
        case .leftArrow:
            cursor = max(cursor - 1, 0)
            if cursor < scroll { scroll -= 1 }
        case .home,
            _ where controlLetter == UInt8(ascii: "a"):
            cursor = 0
        case .end,
            _ where controlLetter == UInt8(ascii: "e"):
            cursor = bytes.count
        default: break
        }
        return nil
    }

    /// Types a text a character at a time (`Field_Paste`, `cl_keys.c`).
    ///
    /// Control characters in it act as if typed, except ctrl-V, which would paste without end. Bytes of 0x80
    /// or more are dropped, because id passes them on as negative numbers.
    ///
    /// ```swift
    /// field.paste(clipboard, isOverstriking: false)
    /// ```
    ///
    /// - Parameters:
    ///   - text: The clipboard's text.
    ///   - isOverstriking: `true` to replace the characters after the cursor; `false` to insert.
    public mutating func paste(_ text: String, isOverstriking: Bool) {
        for byte in text.gameBytes where byte < 0x80 { _ = type(byte, isOverstriking: isOverstriking) }
    }

    /// Replaces the text with a completed command.
    ///
    /// ```swift
    /// if let completion = CommandCompletion(of: field.text, names: names) { field.replace(with: completion) }
    /// ```
    ///
    /// - Parameter completion: The completed line.
    public mutating func replace(with completion: CommandCompletion) {
        bytes = completion.text.gameBytes
        cursor = completion.cursor
    }

    /// Returns the first byte to draw, after moving the scroll back if the text got shorter than it reaches
    /// (the start of `Field_VariableSizeDraw`, `cl_keys.c`).
    ///
    /// A line that fits draws from its start. A longer one draws from ``scroll``, which moves back so that the
    /// visible part, with the cursor's place after the text, is never past the end.
    ///
    /// ```swift
    /// let start = field.scrollToShowEnd()
    /// ```
    ///
    /// - Returns: The offset of the first byte to draw.
    public mutating func scrollToShowEnd() -> Int {
        let length = bytes.count + 1
        guard length > visibleWidth else { return 0 }
        if scroll + visibleWidth > length { scroll = max(length - visibleWidth, 0) }
        return scroll
    }

    /// Returns the control character of a letter.
    ///
    /// - Parameter letter: A lower-case letter.
    /// - Returns: The character that ctrl and the letter type.
    private static func control(_ letter: Unicode.Scalar) -> UInt8 { UInt8(ascii: letter) & 31 }

    /// Deletes the byte before the cursor.
    private mutating func deleteBackwards() {
        guard cursor > 0 else { return }
        cursor -= 1
        bytes.remove(at: cursor)
        if cursor < scroll { scroll -= 1 }
    }

    /// Puts a byte at the cursor, unless the field is full.
    ///
    /// - Parameters:
    ///   - byte: The byte.
    ///   - isOverstriking: `true` to replace the byte under the cursor; `false` to insert before it.
    private mutating func enter(_ byte: UInt8, isOverstriking: Bool) {
        guard (isOverstriking ? cursor : bytes.count) < Self.maximumLength else { return }
        if isOverstriking, cursor < bytes.count { bytes[cursor] = byte } else { bytes.insert(byte, at: cursor) }
        cursor += 1
        if cursor >= visibleWidth { scroll += 1 }
    }
}
