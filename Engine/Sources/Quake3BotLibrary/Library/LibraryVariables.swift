// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_libvar.c (`libvar_t`, `LibVarStringValue`, `LibVarGet`, `LibVarGetString`,
// `LibVarGetValue`, `LibVar`, `LibVarString`, `LibVarValue`, `LibVarSet`, `LibVarChanged`, `LibVarSetNotModified`,
// `LibVarDeAllocAll`)

import Foundation
import Quake3Foundation

/// The bot library's own settings, such as `maxclients` and `bot_reloadcharacters` (`libvar_t`, `l_libvar.c`).
///
/// The server sets them through the library's `BotLibVarSet` export, and the library's code reads them, creating
/// one with a default where it isn't set. Names are compared without case. Each variable keeps its text, the number
/// the library reads from it, and whether it changed since the library last looked.
///
/// ```swift
/// var variables = LibraryVariables()
/// variables.set("maxclients", to: "16")
/// let clients = variables.value("maxclients", default: "4")  // 16
/// ```
public struct LibraryVariables: Sendable {
    /// A setting (`libvar_t`).
    public struct Variable: Sendable, Equatable {
        /// The setting's name, as first created.
        public var name: String

        /// The setting's text.
        public var text: String

        /// The number the text gives (`LibVarStringValue`).
        public var value: Float

        /// A Boolean value that indicates whether the setting changed since ``LibraryVariables/setNotModified(_:)``.
        public var isModified: Bool
    }

    /// The settings, the newest first (`libvarlist`).
    public private(set) var variables: [Variable] = []

    /// Creates an empty set of settings.
    public init() {}

    /// Returns the setting with a name, or `nil` (`LibVarGet`).
    ///
    /// - Parameter name: The name, compared without case.
    /// - Returns: The setting.
    public func variable(_ name: String) -> Variable? { variables.first { Self.matches($0.name, name) } }

    /// Returns the text of a setting, or empty if there is none (`LibVarGetString`).
    ///
    /// - Parameter name: The name.
    /// - Returns: The text.
    public func text(of name: String) -> String { variable(name)?.text ?? "" }

    /// Returns the number of a setting, or 0 if there is none (`LibVarGetValue`).
    ///
    /// - Parameter name: The name.
    /// - Returns: The number.
    public func value(of name: String) -> Float { variable(name)?.value ?? 0 }

    /// Returns a setting, creating it with a text if there is none (`LibVar`).
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - defaultText: The text a new setting gets.
    /// - Returns: The setting.
    @discardableResult
    public mutating func variable(_ name: String, default defaultText: String) -> Variable {
        if let existing = variable(name) { return existing }
        let created = Variable(name: name, text: defaultText, value: Self.number(in: defaultText), isModified: true)
        variables.insert(created, at: 0)
        return created
    }

    /// Returns the text of a setting, creating it with a text if there is none (`LibVarString`).
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - defaultText: The text a new setting gets.
    /// - Returns: The text.
    public mutating func text(_ name: String, default defaultText: String) -> String {
        variable(name, default: defaultText).text
    }

    /// Returns the number of a setting, creating it with a text if there is none (`LibVarValue`).
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - defaultText: The text a new setting gets.
    /// - Returns: The number.
    public mutating func value(_ name: String, default defaultText: String) -> Float {
        variable(name, default: defaultText).value
    }

    /// Sets a setting's text, creating the setting if there is none, and marks it changed (`LibVarSet`).
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - text: The text.
    public mutating func set(_ name: String, to text: String) {
        let value = Self.number(in: text)
        if let index = variables.firstIndex(where: { Self.matches($0.name, name) }) {
            variables[index].text = text
            variables[index].value = value
            variables[index].isModified = true
        } else {
            variables.insert(Variable(name: name, text: text, value: value, isModified: true), at: 0)
        }
    }

    /// Returns `true` if a setting changed since it was last marked unchanged; otherwise, `false`, as for one that
    /// doesn't exist (`LibVarChanged`).
    ///
    /// - Parameter name: The name.
    /// - Returns: Whether it changed.
    public func isModified(_ name: String) -> Bool { variable(name)?.isModified ?? false }

    /// Marks a setting unchanged (`LibVarSetNotModified`).
    ///
    /// - Parameter name: The name.
    public mutating func setNotModified(_ name: String) {
        if let index = variables.firstIndex(where: { Self.matches($0.name, name) }) {
            variables[index].isModified = false
        }
    }

    /// Removes every setting (`LibVarDeAllocAll`).
    public mutating func removeAll() { variables.removeAll() }

    /// Returns `true` if two names are equal without case, as `Q_stricmp` compares them; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - first: One name.
    ///   - second: The other.
    /// - Returns: Whether they match.
    private static func matches(_ first: String, _ second: String) -> Bool {
        first.compareIgnoringCase(second) == .orderedSame
    }

    /// Returns the number a setting's text gives (`LibVarStringValue`).
    ///
    /// Only digits and one point count; any other character makes the number 0. As in id's code the character
    /// after the point is taken as a digit whatever it is, the arithmetic is in `float` with the whole part
    /// multiplied in `double`, and the fraction's divisor is a 32-bit `int` that wraps. Where id read past a point
    /// at the end of the text, the port stops.
    ///
    /// ```swift
    /// LibraryVariables.number(in: "0.25")  // 0.25
    /// LibraryVariables.number(in: "-1")    // 0
    /// ```
    ///
    /// - Parameter text: The text.
    /// - Returns: The number.
    static func number(in text: String) -> Float {
        let bytes = text.gameBytes
        var divisor: Int32 = 0
        var value: Float = 0
        var index = 0
        while index < bytes.count {
            if !(UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[index]) {
                guard divisor == 0 && bytes[index] == UInt8(ascii: ".") else { return 0 }
                divisor = 10
                index += 1
            }
            let digit = Float(index < bytes.count ? Int32(Int8(bitPattern: bytes[index])) - 48 : -48)
            if divisor != 0 {
                value += digit / Float(divisor)
                divisor &*= 10
            } else {
                value = Float(Double(value) * 10 + Double(digit))
            }
            index += 1
        }
        return value
    }
}
