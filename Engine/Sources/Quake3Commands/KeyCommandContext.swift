// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A console that also has key bindings (`cl_keys.c`).
///
/// A dedicated server's console is only a ``CommandContext``; a client's is this too.
///
/// ```swift
/// host.registerKeyCommands()
/// host.addCommandText("bind MOUSE1 +attack\n")
/// ```
public protocol KeyCommandContext: CommandContext {
    /// The command each key runs.
    var bindings: KeyBindings { get set }
}

extension KeyCommandContext {
    /// Adds `bind`, `unbind`, `unbindall` and `bindlist` (`CL_InitKeyCommands`).
    ///
    /// ```swift
    /// host.registerKeyCommands()
    /// ```
    public mutating func registerKeyCommands() {
        addCommand("bind") { arguments, console in console.bind(arguments) }
        addCommand("unbind") { arguments, console in
            guard arguments.count == 2 else { return console.print("unbind <key> : remove commands from a key\n") }
            guard let key = console.key(named: arguments[1]) else { return }
            console.bind(key, to: "")
        }
        addCommand("unbindall") { _, console in
            console.bindings.clear()
            console.variables.modifiedFlags.insert(.archive)
        }
        addCommand("bindlist") { _, console in
            for (key, command) in console.bindings.all { console.print("\(key.name) \"\(command)\"\n") }
        }
    }

    /// Binds a key, and marks the configuration as changed so that it is saved (`Key_SetBinding`).
    ///
    /// ```swift
    /// host.bind(.space, to: "+moveup")
    /// ```
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - command: The command, or an empty text for none.
    public mutating func bind(_ key: KeyCode, to command: String) {
        bindings[key] = command
        variables.modifiedFlags.insert(.archive)
    }

    /// Adds the commands of a key that went down or up to the buffer (`CL_KeyEvent`).
    ///
    /// Pressing a controller button that has no binding says so on the console.
    ///
    /// ```swift
    /// host.runBinding(of: .mouse1, isDown: true, time: event.time)
    /// ```
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - isDown: `true` for a press or a repeat; `false` for a release.
    ///   - time: The event's time in milliseconds.
    public mutating func runBinding(of key: KeyCode, isDown: Bool, time: Int) {
        // id reports keys from 200, which is JOY16, up.
        if isDown, bindings[key] == nil, key.rawValue >= 200 {
            print("\(key.name) is unbound, use controls menu to set.\n")
        }
        for text in bindings.commands(for: key, isDown: isDown, time: time) { addCommandText(text) }
    }

    /// Binds a key to the rest of the line, or shows its binding (`Key_Bind_f`).
    ///
    /// - Parameter arguments: The line, with the key's name and an optional command.
    private mutating func bind(_ arguments: CommandArguments) {
        guard arguments.count > 1 else { return print("bind <key> [command] : attach a command to a key\n") }
        guard let key = key(named: arguments[1]) else { return }
        if arguments.count > 2 {
            bind(key, to: arguments.joined(from: 2))
        } else if let command = bindings[key] {
            print("\"\(arguments[1])\" = \"\(command)\"\n")
        } else {
            print("\"\(arguments[1])\" is not bound\n")
        }
    }

    /// Returns the key with a name, and says so on the console when there is none.
    ///
    /// - Parameter name: The name as typed.
    /// - Returns: The key, or `nil` when no key has the name.
    private mutating func key(named name: String) -> KeyCode? {
        let key = KeyCode(named: name)
        if key == nil { print("\"\(name)\" isn't a valid key\n") }
        return key
    }
}
