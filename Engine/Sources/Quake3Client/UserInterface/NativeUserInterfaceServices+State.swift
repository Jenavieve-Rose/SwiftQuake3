// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

extension NativeUserInterfaceServices {
    // MARK: Keys

    /// Returns a key's name, `<KEY NOT FOUND>` for -1 and `<OUT OF RANGE>` past the last key
    /// (`trap_Key_KeynumToStringBuf`).
    ///
    /// - Parameter key: The key's number.
    /// - Returns: The name.
    func keyName(_ key: Int32) -> String {
        key == -1 ? "<KEY NOT FOUND>" : Self.keyCode(key)?.name ?? "<OUT OF RANGE>"
    }

    /// Returns the command bound to a key, empty when there is none (`trap_Key_GetBindingBuf`).
    ///
    /// - Parameter key: The key's number.
    /// - Returns: The command.
    func keyBinding(_ key: Int32) -> String { Self.keyCode(key).flatMap { client.bindings[$0] } ?? "" }

    /// Binds a command to a key; a number that is no key does nothing (`trap_Key_SetBinding`).
    ///
    /// - Parameters:
    ///   - key: The key's number.
    ///   - command: The command.
    func setKeyBinding(_ key: Int32, to command: String) {
        guard let code = Self.keyCode(key) else { return }
        client.shell.bind(code, to: command)
    }

    /// Returns `true` if a key is held; otherwise, `false` (`trap_Key_IsDown`).
    ///
    /// - Parameter key: The key's number.
    /// - Returns: Whether it is down.
    func isKeyDown(_ key: Int32) -> Bool { Self.keyCode(key).map { client.keys.isDown($0) } ?? false }

    /// A Boolean value that indicates whether typing replaces characters rather than inserting them
    /// (`trap_Key_GetOverstrikeMode`, `trap_Key_SetOverstrikeMode`).
    var isOverstriking: Bool {
        get { client.isOverstriking }
        set { client.isOverstriking = newValue }
    }

    /// Releases every held key, calling `module` back for the user interface's part (`trap_Key_ClearStates`).
    ///
    /// - Parameter module: The module that is running, which is out of the client's property while it runs.
    /// - Throws: `EngineError` when a module or a command fails.
    func clearKeyStates<Module: UserInterfaceModule & ~Copyable>(in module: inout Module) throws(EngineError) {
        let client = client
        try client.clearKeyStates { kind, command, values throws(EngineError) in
            guard kind == .userInterface else { return try client.callModule(kind, command, values) }
            return try LoadedUserInterface.callNative(&module, command, values).get()
        }
    }

    /// The bits of who takes the keys: 1 the console, 2 the user interface, 4 the messages, 8 the cgame
    /// (`trap_Key_GetCatcher`, `trap_Key_SetCatcher`).
    var keyCatchers: Int32 {
        get { client.keyCatchers.rawValue }
        set { client.keyCatchers = KeyCatchers(rawValue: newValue) }
    }

    /// Returns the clipboard's text, always empty as for the bytecode (`trap_GetClipboardData`).
    ///
    /// - Returns: The text.
    func clipboard() -> String { "" }

    /// Returns the key with a number, or `nil` outside 0 to 255.
    ///
    /// - Parameter number: The key's number.
    /// - Returns: The key.
    private static func keyCode(_ number: Int32) -> KeyCode? {
        (0...255).contains(number) ? KeyCode(rawValue: UInt8(number)) : nil
    }

    // MARK: Client

    /// Returns what the renderer can do (`trap_GetGlconfig`).
    ///
    /// - Returns: The configuration.
    func graphicsConfiguration() -> GraphicsConfiguration {
        let source = client.configuration
        var configuration = GraphicsConfiguration()
        configuration.rendererName = source.rendererName
        configuration.vendorName = source.vendorName
        configuration.versionName = source.versionName
        configuration.extensions = source.extensions
        configuration.maximumTextureSize = source.maximumTextureSize
        configuration.maximumActiveTextures = source.maximumActiveTextures
        configuration.colourBits = source.colourBits
        configuration.depthBits = source.depthBits
        configuration.stencilBits = source.stencilBits
        configuration.driverType = source.driverType
        configuration.hardwareType = source.hardwareType
        configuration.supportsGamma = source.supportsGamma
        configuration.textureCompression = source.textureCompression
        configuration.canAddTextures = source.canAddTextures
        configuration.width = source.width
        configuration.height = source.height
        configuration.windowAspect = source.windowAspect
        configuration.displayFrequency = source.displayFrequency
        configuration.isFullscreen = source.isFullscreen
        configuration.isStereo = source.isStereo
        configuration.isMultithreaded = source.isMultithreaded
        return configuration
    }

    /// Returns the menus' view of the connection (`trap_GetClientState`, `GetClientState`).
    ///
    /// - Returns: The state.
    func clientState() -> UserInterfaceClientState {
        var state = UserInterfaceClientState()
        state.connectionState = client.state.rawValue
        state.connectPacketCount = client.connection.connectPacketCount
        state.clientNumber = client.level.snapshot.player.clientNumber
        state.serverName = client.serverName
        state.updateInformation = client.updateInformation
        state.message = client.connection.serverMessage
        return state
    }

    /// Returns a configuration string of the game state, or `nil` when it is unset or out of range
    /// (`trap_GetConfigString`).
    ///
    /// - Parameter index: The string's number.
    /// - Returns: The string.
    func configurationString(_ index: Int32) -> String? {
        let gameState = client.level.gameState
        guard index >= 0, Int(index) < GameStateText.count, gameState.offsets[Int(index)] != 0 else { return nil }
        return gameState.string(at: Int(index))
    }

    // MARK: Server lists

    /// Returns the number of servers in a list, 0 until Phase 15 (`trap_LAN_GetServerCount`).
    ///
    /// - Parameter source: The list.
    /// - Returns: The count.
    func serverCount(source: Int32) -> Int32 { 0 }

    /// Returns a server's address, empty until Phase 15 (`trap_LAN_GetServerAddressString`).
    ///
    /// - Parameters:
    ///   - source: The list.
    ///   - index: The server's place in it.
    /// - Returns: The address.
    func serverAddress(source: Int32, index: Int32) -> String { "" }

    /// Returns the number of pings waiting, 0 until Phase 15 (`trap_LAN_GetPingQueueCount`).
    ///
    /// - Returns: The count.
    func pingQueueCount() -> Int32 { 0 }

    /// Forgets a ping, nothing until Phase 15 (`trap_LAN_ClearPing`).
    ///
    /// - Parameter index: The ping's place.
    func clearPing(_ index: Int32) {}

    /// Returns a ping's address and time, empty until Phase 15 (`trap_LAN_GetPing`).
    ///
    /// - Parameter index: The ping's place.
    /// - Returns: The address and the time in milliseconds.
    func ping(_ index: Int32) -> (address: String, time: Int32) { ("", 0) }

    /// Returns a ping's information string, empty until Phase 15 (`trap_LAN_GetPingInfo`).
    ///
    /// - Parameter index: The ping's place.
    /// - Returns: The information.
    func pingInformation(_ index: Int32) -> String { "" }

    // MARK: CD key

    /// Returns the 16 characters of the CD key the menus see (`trap_GetCDKey`).
    ///
    /// - Returns: The key.
    /// - Throws: `EngineError` when the module's question fails.
    func cdKey() throws(EngineError) -> String {
        try client.usesOwnCDKey() ? String(client.cdKey.suffix(16)) : String(client.cdKey.prefix(16))
    }

    /// Stores the 16 characters of the CD key the menus set (`trap_SetCDKey`).
    ///
    /// - Parameter key: The key; only its first 16 bytes count.
    /// - Throws: `EngineError` when the module's question fails.
    func setCDKey(_ key: String) throws(EngineError) {
        let text = String(gameBytes: key.gameBytes.prefix(16).prefix { $0 != 0 })
        client.cdKey =
            try client.usesOwnCDKey()
            ? String(client.cdKey.prefix(16)) + text : text + String(client.cdKey.dropFirst(16))
        client.variables.modifiedFlags.insert(.archive)
    }

    /// Returns `true` if a CD key is valid; otherwise, `false` (`trap_VerifyCDKey`).
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - checksum: Its two-digit checksum, or `nil` to check only the characters.
    /// - Returns: Whether it is valid.
    func verifyCDKey(_ key: String, checksum: String?) -> Bool { GameClient.isValidCDKey(key, checksum: checksum) }

    /// Tells PunkBuster to start or stop, which this engine has not (`trap_SetPbClStatus`).
    ///
    /// - Parameter status: 1 to start, 0 to stop.
    func setPunkBusterStatus(_ status: Int32) {}
}
