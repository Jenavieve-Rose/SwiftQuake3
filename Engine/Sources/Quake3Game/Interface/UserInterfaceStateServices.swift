// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A type that answers the native `q3_ui` module's questions about the client: the keys, the window, the
/// connection, the server lists and the CD key (`trap_Key_*`, `trap_Get*`, `trap_LAN_*` and the CD key's calls
/// of `ui_syscalls.c`).
///
/// It is the part of ``UserInterfaceServices`` that reads and changes the client's state rather than its
/// renderer. Each method does what the client does for the matching `UserInterfaceImport` call of the bytecode.
///
/// ```swift
/// services.keyCatchers = services.keyCatchers | 2  // KEYCATCH_UI
/// let size = services.graphicsConfiguration()
/// ```
public protocol UserInterfaceStateServices: AnyObject {
    // MARK: Keys

    /// Returns a key's name, as the binding menus show it (`trap_Key_KeynumToStringBuf`).
    ///
    /// - Parameter key: The key's number; -1 and numbers past the last key have names that say so.
    /// - Returns: The name, whole.
    func keyName(_ key: Int32) -> String

    /// Returns the command bound to a key, or the empty string (`trap_Key_GetBindingBuf`).
    ///
    /// - Parameter key: The key's number.
    /// - Returns: The command, whole.
    func keyBinding(_ key: Int32) -> String

    /// Binds a command to a key (`trap_Key_SetBinding`).
    ///
    /// - Parameters:
    ///   - key: The key's number; a number that is not a key does nothing.
    ///   - command: The command, or empty to unbind.
    func setKeyBinding(_ key: Int32, to command: String)

    /// Returns `true` if a key is held down; otherwise, `false` (`trap_Key_IsDown`).
    ///
    /// - Parameter key: The key's number.
    /// - Returns: Whether it is down.
    func isKeyDown(_ key: Int32) -> Bool

    /// A Boolean value that indicates whether typing replaces characters rather than inserting them
    /// (`trap_Key_GetOverstrikeMode` and `trap_Key_SetOverstrikeMode`).
    var isOverstriking: Bool { get set }

    /// Lets every key up, passing each that was down to the module that catches it (`trap_Key_ClearStates`).
    ///
    /// - Parameter module: The module that is running, which is out of the client's property while it runs.
    /// - Throws: `EngineError` when a module fails on a key.
    func clearKeyStates<Module: UserInterfaceModule & ~Copyable>(in module: inout Module) throws(EngineError)

    /// The input the modules receive besides the game: the `KEYCATCH_*` bits (`trap_Key_GetCatcher` and
    /// `trap_Key_SetCatcher`).
    ///
    /// Bit 0 is the console, bit 1 the user interface, bit 2 the chat line and bit 3 the cgame.
    var keyCatchers: Int32 { get set }

    /// Returns the text on the clipboard, which this client keeps empty (`trap_GetClipboardData`).
    ///
    /// - Returns: The text, whole.
    func clipboard() -> String

    // MARK: Client

    /// Returns what the renderer can do and its window's size (`trap_GetGlconfig`).
    ///
    /// - Returns: The configuration.
    func graphicsConfiguration() -> GraphicsConfiguration

    /// Returns the connection as the menus see it (`trap_GetClientState`).
    ///
    /// - Returns: The state.
    func clientState() -> UserInterfaceClientState

    /// Returns a configuration string of the game state (`trap_GetConfigString`).
    ///
    /// - Parameter index: The string's number.
    /// - Returns: The string, whole; `nil` for a number out of range, and the empty string for one the server
    ///   never set, where id's call answers false.
    func configurationString(_ index: Int32) -> String?

    // MARK: Server lists

    /// Returns the number of servers in a list (`trap_LAN_GetServerCount`).
    ///
    /// - Parameter source: The list: 0 local, 1 the internet's, 2 the master's, 3 the favourites.
    /// - Returns: The count.
    func serverCount(source: Int32) -> Int32

    /// Returns a server's address in a list (`trap_LAN_GetServerAddressString`).
    ///
    /// - Parameters:
    ///   - source: The list.
    ///   - index: The server's place in the list.
    /// - Returns: The address, whole, or empty.
    func serverAddress(source: Int32, index: Int32) -> String

    /// Returns the number of pings waiting for an answer (`trap_LAN_GetPingQueueCount`).
    ///
    /// - Returns: The count.
    func pingQueueCount() -> Int32

    /// Forgets a ping (`trap_LAN_ClearPing`).
    ///
    /// - Parameter index: The ping's slot.
    func clearPing(_ index: Int32)

    /// Returns a ping's address and time (`trap_LAN_GetPing`).
    ///
    /// - Parameter index: The ping's slot.
    /// - Returns: The address, empty for a free slot, and the time in milliseconds: 0 while waiting.
    func ping(_ index: Int32) -> (address: String, time: Int32)

    /// Returns the information a pinged server sent back (`trap_LAN_GetPingInfo`).
    ///
    /// - Parameter index: The ping's slot.
    /// - Returns: The info string, whole, or empty.
    func pingInformation(_ index: Int32) -> String

    // MARK: CD key

    /// Returns the CD key the client holds for this game (`trap_GetCDKey`).
    ///
    /// - Returns: The 16 characters of the key.
    /// - Throws: `EngineError` when asking the module whether it keeps a key of its own fails.
    func cdKey() throws(EngineError) -> String

    /// Saves a CD key (`trap_SetCDKey`).
    ///
    /// - Parameter key: The key's characters, up to 16.
    /// - Throws: `EngineError` when asking the module whether it keeps a key of its own fails.
    func setCDKey(_ key: String) throws(EngineError)

    /// Returns `true` if a CD key is made of the right characters and its checksum matches; otherwise, `false`
    /// (`trap_VerifyCDKey`).
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - checksum: The two-digit checksum, or `nil` to check only the characters.
    /// - Returns: Whether it is valid.
    func verifyCDKey(_ key: String, checksum: String?) -> Bool

    /// Sets PunkBuster's state, which this client doesn't have (`trap_SetPbClStatus`).
    ///
    /// - Parameter status: The state the module asks for.
    func setPunkBusterStatus(_ status: Int32)
}
