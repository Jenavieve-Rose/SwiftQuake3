// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The commands a console knows, by name (`cmd_functions`, `cmd.c`).
///
/// Each name has a handler that receives the line's words and the ``CommandContext`` it runs in. A name can
/// also be a placeholder: it shows in lists and completion, but a game module or the server carries it out.
/// Names are kept apart by case when they are added and removed, and found in any case when they are run.
///
/// ```swift
/// var commands = CommandRegistry<Host>()
/// commands.add("quit") { _, host in host.isQuitting = true }
/// ```
public struct CommandRegistry<Context>: Sendable {
    /// A closure that carries out a command.
    public typealias Handler = @Sendable (CommandArguments, inout Context) throws(EngineError) -> Void

    /// What a name stands for.
    enum Command: Sendable {
        /// A command that runs here.
        case handler(Handler)

        /// A name that something outside the console carries out.
        case placeholder
    }

    /// A name and its command.
    private struct Entry: Sendable {
        /// The name as it was added.
        let name: String

        /// The name in lower case, to find it by.
        let key: String

        /// What the name stands for.
        let command: Command
    }

    /// The entries, the most recently added or run first.
    private var entries: [Entry] = []

    /// Creates a registry with no commands.
    public init() {}

    /// The names in the order id lists and completes them, the most recently added or run first.
    ///
    /// - Complexity: O(*n*), where *n* is the number of commands.
    public var names: [String] { entries.map(\.name) }

    /// Adds a command, unless its name is taken (`Cmd_AddCommand`).
    ///
    /// ```swift
    /// commands.add("quit") { _, host in host.isQuitting = true }
    /// ```
    ///
    /// - Parameters:
    ///   - name: The command's name.
    ///   - handler: The closure that carries it out.
    /// - Returns: `true` if the command was added; `false` if the exact name exists already.
    @discardableResult
    public mutating func add(_ name: String, handler: @escaping Handler) -> Bool {
        insert(name, .handler(handler))
    }

    /// Adds a name that something outside the console carries out, unless it is taken.
    ///
    /// ```swift
    /// commands.addPlaceholder("weapnext")  // cgame's
    /// ```
    ///
    /// - Parameter name: The command's name.
    public mutating func addPlaceholder(_ name: String) {
        _ = insert(name, .placeholder)
    }

    /// Removes a command (`Cmd_RemoveCommand`).
    ///
    /// ```swift
    /// commands.remove("weapnext")
    /// ```
    ///
    /// - Parameter name: The exact name. Nothing happens when it is absent.
    public mutating func remove(_ name: String) {
        if let index = entries.firstIndex(where: { $0.name == name }) { entries.remove(at: index) }
    }

    /// Returns the command for a name in any case, and moves it to the front.
    ///
    /// - Parameter name: The first word of a line.
    /// - Returns: The command, or `nil` when there is none.
    mutating func command(named name: String) -> Command? {
        let key = name.lowercasedASCII
        guard let index = entries.firstIndex(where: { $0.key == key }) else { return nil }
        let entry = entries.remove(at: index)
        entries.insert(entry, at: 0)
        return entry.command
    }

    /// Adds an entry at the front, unless its name is taken.
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - command: What it stands for.
    /// - Returns: `true` if the entry was added; otherwise, `false`.
    private mutating func insert(_ name: String, _ command: Command) -> Bool {
        if entries.contains(where: { $0.name == name }) { return false }
        entries.insert(Entry(name: name, key: name.lowercasedASCII, command: command), at: 0)
        return true
    }
}
