// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// The console's variables and the rules for changing them (`cvar.c`).
///
/// Code registers the variables it uses with their defaults, then reads them by name or, faster, by
/// ``ConsoleVariableHandle``. Every change names who makes it: the engine can set anything, while the player is
/// held to the variable's flags. What id's code would print collects as notices, and ``modifiedFlags`` tells
/// the client and server which info strings to send again and whether the configuration needs saving.
///
/// ```swift
/// var variables = ConsoleVariables()
/// try variables.register("com_maxfps", defaultValue: "85", flags: .archive)
/// try variables.set("com_maxfps", to: "125", by: .player)
/// variables.integer("com_maxfps")  // 125
/// ```
public struct ConsoleVariables: Sendable {
    /// Who changes a variable.
    public enum Setter: Sendable {
        /// Engine or game code, which no flag holds back.
        case engine

        /// The player, through the console, a script or a menu.
        case player
    }

    /// The most variables there can be, removed ones included (`MAX_CVARS`, `cvar.c`).
    public static let capacity = 1024

    /// The name a variable gets when the one asked for holds a backslash, quote or semicolon.
    private static let invalidName = "BADNAME"

    /// The size of id's buffer for a number's text, with its terminating zero (`Cvar_SetValue`, `cvar.c`).
    private static let numberTextSize = 32

    /// The flags of every variable changed since the owner of a flag last removed it (`cvar_modifiedFlags`).
    public var modifiedFlags: ConsoleVariableFlags = []

    /// The variables in the order of registration. `cvar_restart` leaves an empty slot where it removes one.
    var slots: [ConsoleVariable?] = []

    /// The position of each variable, by its name in lower case.
    var positions: [String: Int] = [:]

    /// The notices not taken yet.
    private var notices: [ConsoleNotice] = []

    /// Creates a console's variables, with cheats allowed until a server says otherwise (`Cvar_Init`).
    public init() {
        _ = insert(ConsoleVariable(name: "sv_cheats", value: "1", flags: [.readOnly, .systemInfo]))
    }

    /// The number of slots in use, removed variables included.
    public var slotCount: Int { slots.count }

    /// The variables, the newest first, which is the order id lists them in.
    ///
    /// - Complexity: O(*n*), where *n* is the number of variables.
    public var all: [ConsoleVariable] { slots.reversed().compactMap(\.self) }

    /// The names of the variables, the newest first.
    ///
    /// - Complexity: O(*n*), where *n* is the number of variables.
    public var names: [String] { all.map(\.name) }

    /// The variable with a name in any case, or `nil` when there is none (`Cvar_FindVar`).
    ///
    /// - Parameter name: The name.
    public subscript(name: String) -> ConsoleVariable? {
        position(of: name).flatMap { slots[$0] }
    }

    /// Returns the handle of the variable with a name in any case.
    ///
    /// ```swift
    /// if let handle = variables.handle(of: "sv_maxclients"), variables.takeModification(of: handle) { resize() }
    /// ```
    ///
    /// - Parameter name: The name.
    /// - Returns: The handle, or `nil` when there is no such variable.
    public func handle(of name: String) -> ConsoleVariableHandle? {
        position(of: name).map { ConsoleVariableHandle(rawValue: $0) }
    }

    /// The variable a handle stands for, or `nil` when it was removed or never existed.
    ///
    /// - Parameter handle: The handle from registration.
    public subscript(handle: ConsoleVariableHandle) -> ConsoleVariable? {
        slots.indices.contains(handle.rawValue) ? slots[handle.rawValue] : nil
    }

    /// Creates a variable, or adds to the rules of one that exists (`Cvar_Get`).
    ///
    /// A variable that exists keeps its value. If the player made it, the code's default becomes its reset
    /// value. A value that waited for a restart takes effect now.
    ///
    /// ```swift
    /// let mode = try variables.register("r_mode", defaultValue: "3", flags: [.archive, .latched])
    /// ```
    ///
    /// - Parameters:
    ///   - name: The name. One with a backslash, quote or semicolon becomes `BADNAME`.
    ///   - defaultValue: The value of a new variable.
    ///   - flags: The rules to add.
    /// - Returns: The variable's handle.
    /// - Throws: ``EngineError/fatal(_:)`` when there is no room for another variable.
    @discardableResult
    public mutating func register(
        _ name: String, defaultValue: String, flags: ConsoleVariableFlags = []
    ) throws(EngineError) -> ConsoleVariableHandle {
        let name = validated(name)
        guard let position = position(of: name), var variable = slots[position] else {
            guard slots.count < Self.capacity else { throw .fatal("MAX_CVARS") }
            return insert(ConsoleVariable(name: name, value: defaultValue, flags: flags))
        }
        if variable.flags.contains(.userCreated), !flags.contains(.userCreated), !defaultValue.isEmpty {
            variable.flags.remove(.userCreated)
            variable.resetValue = defaultValue
            modifiedFlags.formUnion(flags)
        }
        variable.flags.formUnion(flags)
        if variable.resetValue.isEmpty {
            variable.resetValue = defaultValue
        } else if !defaultValue.isEmpty, variable.resetValue != defaultValue {
            let values = "\"\(variable.resetValue)\" and \"\(defaultValue)\""
            notices.append(
                ConsoleNotice("Warning: cvar \"\(name)\" given initial values: \(values)\n", isForDevelopers: true))
        }
        let latched = variable.latchedValue
        variable.latchedValue = nil
        slots[position] = variable
        if let latched { change(position, named: name, to: latched, by: .engine) }
        return ConsoleVariableHandle(rawValue: position)
    }

    /// Sets a variable if its rules let the setter, and creates it if it is missing (`Cvar_Set2`).
    ///
    /// ```swift
    /// try variables.set("cg_fov", to: "100", by: .player)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The variable's name, in any case.
    ///   - value: The new value.
    ///   - setter: Who sets it. A refusal leaves a notice and changes nothing.
    /// - Returns: The variable's handle.
    /// - Throws: ``EngineError/fatal(_:)`` when there is no room for another variable.
    @discardableResult
    public mutating func set(
        _ name: String, to value: String, by setter: Setter = .engine
    ) throws(EngineError) -> ConsoleVariableHandle {
        let name = validated(name)
        guard let position = position(of: name) else {
            return try register(name, defaultValue: value, flags: setter == .player ? .userCreated : [])
        }
        change(position, named: name, to: value, by: setter)
        return ConsoleVariableHandle(rawValue: position)
    }

    /// Sets a variable to a number, written without a fraction when it has none (`Cvar_SetValue`).
    ///
    /// ```swift
    /// try variables.set("cg_fov", to: 100)  // "100"
    /// ```
    ///
    /// - Parameters:
    ///   - name: The variable's name, in any case.
    ///   - number: The new value.
    /// - Returns: The variable's handle.
    /// - Throws: ``EngineError/fatal(_:)`` when there is no room for another variable.
    @discardableResult
    public mutating func set(_ name: String, to number: Float) throws(EngineError) -> ConsoleVariableHandle {
        try set(name, to: String(number.consoleText.prefix(Self.numberTextSize - 1)))
    }

    /// Gives a variable its reset value, if its rules let the setter (`Cvar_Reset`).
    ///
    /// ```swift
    /// variables.reset("cg_fov", by: .player)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The variable's name, in any case. Nothing happens when there is none.
    ///   - setter: Who resets it.
    public mutating func reset(_ name: String, by setter: Setter = .engine) {
        let name = validated(name)
        guard let position = position(of: name), let variable = slots[position] else { return }
        change(position, named: name, to: variable.resetValue, by: setter)
    }

    /// Adds rules to a variable without reporting a modification.
    ///
    /// - Parameters:
    ///   - flags: The rules to add.
    ///   - name: The variable's name, in any case. Nothing happens when there is none.
    mutating func addFlags(_ flags: ConsoleVariableFlags, to name: String) {
        guard let position = position(of: name) else { return }
        slots[position]?.flags.formUnion(flags)
    }

    /// Returns `true` if a variable changed since the last call; otherwise, `false`.
    ///
    /// ```swift
    /// if variables.takeModification(of: gamma) { updateGamma() }
    /// ```
    ///
    /// - Parameter handle: The variable's handle.
    /// - Returns: `true` the first time after a change; otherwise, `false`.
    public mutating func takeModification(of handle: ConsoleVariableHandle) -> Bool {
        guard self[handle]?.isModified == true else { return false }
        slots[handle.rawValue]?.isModified = false
        return true
    }

    /// Returns the notices since the last call, and forgets them.
    ///
    /// ```swift
    /// for notice in variables.takeNotices() { print(notice.text) }
    /// ```
    ///
    /// - Returns: The notices, the oldest first.
    public mutating func takeNotices() -> [ConsoleNotice] {
        defer { notices = [] }
        return notices
    }

    /// Adds a notice.
    ///
    /// - Parameter text: The line, with its line break.
    mutating func note(_ text: String) { notices.append(ConsoleNotice(text)) }

    /// Returns a variable's slot.
    ///
    /// - Parameter name: The name, in any case.
    /// - Returns: The slot's position, or `nil` when there is no such variable.
    private func position(of name: String) -> Int? { positions[name.lowercasedASCII] }

    /// Puts a new variable in the next slot.
    ///
    /// - Parameter variable: The variable.
    /// - Returns: Its handle.
    private mutating func insert(_ variable: ConsoleVariable) -> ConsoleVariableHandle {
        positions[variable.name.lowercasedASCII] = slots.count
        slots.append(variable)
        return ConsoleVariableHandle(rawValue: slots.count - 1)
    }

    /// Returns a name, or the stand-in for one that would break info strings or scripts (`Cvar_ValidateString`).
    ///
    /// - Parameter name: The name asked for.
    /// - Returns: The name to use.
    private mutating func validated(_ name: String) -> String {
        guard name.utf8.contains(where: { [UInt8(ascii: "\\"), UInt8(ascii: "\""), UInt8(ascii: ";")].contains($0) })
        else { return name }
        note("invalid cvar name string: \(name)\n")
        return Self.invalidName
    }

    /// Changes a variable that exists, as far as its rules let the setter.
    ///
    /// The flags count as modified even when the change is then refused, as in id's code.
    ///
    /// - Parameters:
    ///   - position: The variable's slot.
    ///   - name: The name to use in notices, as it was typed.
    ///   - value: The new value.
    ///   - setter: Who changes it.
    mutating func change(_ position: Int, named name: String, to value: String, by setter: Setter) {
        guard var variable = slots[position], variable.value != value else { return }
        modifiedFlags.formUnion(variable.flags)
        switch setter {
        case .engine:
            variable.latchedValue = nil
            variable.change(to: value)
        case .player where variable.flags.contains(.readOnly):
            note("\(name) is read only.\n")
        case .player where variable.flags.contains(.initialisation):
            note("\(name) is write protected.\n")
        case .player where variable.flags.contains(.latched):
            if variable.latchedValue == value { return }
            note("\(name) will be changed upon restarting.\n")
            variable.latchedValue = value
            variable.isModified = true
            variable.modificationCount += 1
        case .player where variable.flags.contains(.cheat) && integer("sv_cheats") == 0:
            note("\(name) is cheat protected.\n")
        case .player:
            variable.change(to: value)
        }
        slots[position] = variable
    }
}
