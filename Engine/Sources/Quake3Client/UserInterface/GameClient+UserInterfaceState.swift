// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3Networking
import Quake3VM

extension GameClient {
    /// Answers the user interface's calls of keys and the clipboard (`cl_keys.c`, `cl_ui.c`).
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The user interface's memory.
    /// - Returns: The call's answer.
    /// - Throws: `VMError.Reason` for an address outside the memory.
    func performKeyCall(
        _ call: UserInterfaceImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        let number = arguments.integer(0, in: memory)
        let key = (0...255).contains(number) ? KeyCode(rawValue: UInt8(number)) : nil
        switch call {
        case .keyName:
            let name = number == -1 ? "<KEY NOT FOUND>" : key?.name ?? "<OUT OF RANGE>"
            try memory.writeString(
                name, at: try arguments.address(1, in: memory), capacity: arguments.count(2, in: memory))
        case .keyBinding:
            try memory.writeString(
                key.flatMap { bindings[$0] } ?? "", at: try arguments.address(1, in: memory),
                capacity: arguments.count(2, in: memory))
        case .setKeyBinding:
            guard let key else { return 0 }
            shell.bind(key, to: try arguments.string(1, in: memory))
        case .isKeyDown: return key.map { keys.isDown($0) ? 1 : 0 } ?? 0
        case .isOverstriking: return isOverstriking ? 1 : 0
        case .setOverstriking: isOverstriking = number != 0
        case .keyCatchers: return keyCatchers.rawValue
        case .setKeyCatchers: keyCatchers = KeyCatchers(rawValue: number)
        case .clipboard:
            try memory.writeString(
                "", at: try arguments.address(0, in: memory), capacity: arguments.count(1, in: memory))
        default: break
        }
        return 0
    }

    /// Answers the user interface's calls about the client: what the renderer can do, the connection, the
    /// configuration strings and the CD key.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The user interface's memory.
    /// - Returns: The call's answer.
    /// - Throws: `EngineError` when the user interface fails; `VMError.Reason` for an address outside the memory.
    func performClientCall(
        _ call: UserInterfaceImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        switch call {
        case .rendererConfiguration:
            try memory.writeBytes(configuration.words, at: try arguments.address(0, in: memory))
        case .clientState: try writeClientState(at: try arguments.address(0, in: memory), in: &memory)
        case .configurationString:
            let index = Int(arguments.integer(0, in: memory))
            let size = arguments.count(2, in: memory)
            guard index >= 0, index < GameStateText.count else { return 0 }
            let buffer = try arguments.address(1, in: memory)
            guard level.gameState.offsets[index] != 0 else {
                if size != 0 { try memory.writeBytes([0], at: buffer) }
                return 0
            }
            try memory.writeString(level.gameState.string(at: index), at: buffer, capacity: size)
            return 1
        case .cdKey:
            let key = try usesOwnCDKey() ? String(cdKey.suffix(16)) : String(cdKey.prefix(16))
            try memory.writeBytes(key.gameBytes + [0], at: try arguments.address(0, in: memory))
        case .setCDKey:
            let bytes = try memory.readBytes(at: try arguments.address(0, in: memory), count: 16)
            let text = String(gameBytes: bytes.prefix { $0 != 0 })
            cdKey = try usesOwnCDKey() ? String(cdKey.prefix(16)) + text : text + String(cdKey.dropFirst(16))
            variables.modifiedFlags.insert(.archive)
        case .verifyCDKey:
            let checksum = arguments.integer(1, in: memory) == 0 ? nil : try arguments.string(1, in: memory)
            return Self.isValidCDKey(try arguments.string(0, in: memory), checksum: checksum) ? 1 : 0
        default: break
        }
        return 0
    }

    /// Returns `true` if the user interface keeps a CD key of its own and a mod runs (`UI_usesUniqueCDKey`);
    /// otherwise, `false`.
    ///
    /// - Returns: Whether the second half of the key is the mod's.
    /// - Throws: `EngineError` when the user interface fails.
    private func usesOwnCDKey() throws(EngineError) -> Bool {
        try variables.register("fs_game", defaultValue: "", flags: [.initialisation, .systemInfo])
        return try callUserInterface(.hasUniqueCDKey) == 1 && !variables.string("fs_game").isEmpty
    }

    /// Writes the menus' view of the connection (`GetClientState`, `cl_ui.c`).
    ///
    /// The `uiClientState_t` holds the state, the count of connection packets, the player's number and three
    /// strings of 1,024 bytes: the server's name, the update server's message and the server's message.
    ///
    /// - Parameters:
    ///   - address: Where the structure goes.
    ///   - memory: The user interface's memory.
    /// - Throws: `VMError.Reason` for an address outside the memory.
    private func writeClientState(at address: VMAddress, in memory: inout VMMemory) throws(VMError.Reason) {
        try memory.writeBytes(
            state.rawValue.littleEndianBytes + connection.connectPacketCount.littleEndianBytes
                + level.snapshot.player.clientNumber.littleEndianBytes, at: address)
        for (index, text) in [serverName, updateInformation, connection.serverMessage].enumerated() {
            try memory.writeString(
                text, at: address.advanced(by: 12 + index * Self.clientStateTextSize),
                capacity: Self.clientStateTextSize)
        }
    }

    /// Answers the user interface's calls of server lists and pings, as for lists that are empty and a client
    /// that has pinged nothing: the master servers and pings come in Phase 15.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The user interface's memory.
    /// - Returns: The call's answer.
    /// - Throws: `VMError.Reason` for an address outside the memory.
    func performServerListCall(
        _ call: UserInterfaceImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws(VMError.Reason) -> Int32 {
        switch call {
        case .ping:
            try writeEmpty(arguments, buffer: 1, size: 2, in: &memory)
            try memory.writeBytes(Int32(0).littleEndianBytes, at: try arguments.address(3, in: memory))
        case .pingInformation: try writeEmpty(arguments, buffer: 1, size: 2, in: &memory)
        case .serverAddress, .serverInformation: try writeEmpty(arguments, buffer: 2, size: 3, in: &memory)
        case .serverPing: return -1
        case .addServer: return -1
        default: break
        }
        return 0
    }

    /// Writes an empty string into a module's buffer.
    ///
    /// - Parameters:
    ///   - arguments: The call's arguments.
    ///   - buffer: The index of the buffer's argument.
    ///   - size: The index of the size's argument.
    ///   - memory: The module's memory.
    /// - Throws: `VMError.Reason` for an address outside the memory.
    private func writeEmpty(
        _ arguments: SystemCallArguments, buffer: Int, size: Int, in memory: inout VMMemory
    ) throws(VMError.Reason) {
        guard arguments.count(size, in: memory) > 0 else { return }
        try memory.writeBytes([0], at: try arguments.address(buffer, in: memory))
    }

    /// Lists a folder's files into a module's buffer (`FS_GetFileList`, `files.c`).
    ///
    /// The folder `$modlist` lists the mods instead, each as its folder and its description.
    ///
    /// - Parameters:
    ///   - folder: The folder.
    ///   - fileExtension: The extension, or an empty text for every file.
    ///   - buffer: Where the names go, each ended by a zero byte.
    ///   - size: The buffer's size.
    ///   - memory: The module's memory.
    /// - Returns: The number of names that fitted.
    /// - Throws: `VMError.Reason` for an address outside the memory.
    func listFiles(
        in folder: String, extension fileExtension: String, into buffer: VMAddress, size: Int,
        in memory: inout VMMemory
    ) throws(VMError.Reason) -> Int32 {
        try memory.writeBytes([0], at: buffer)
        let entries: [[String]] =
            folder.matchesIgnoringCase("$modlist")
            ? files.mods().map { [$0.folder, $0.title] }
            : files.listFiles(in: folder, extension: fileExtension).map { [$0] }
        var list: [UInt8] = []
        var count: Int32 = 0
        for entry in entries {
            let bytes: [UInt8] = entry.flatMap { $0.gameBytes + [UInt8(0)] }
            guard list.count + bytes.count + entry.count < size else { break }
            list += bytes
            count += 1
        }
        try memory.writeBytes(list, at: buffer)
        return count
    }

    /// Returns `true` if a CD key is 16 of the characters keys are made of and, when given, its checksum matches;
    /// otherwise, `false` (`CL_CDKeyValidate`, `cl_main.c`).
    ///
    /// A key is made of `2`, `3`, `7` and the letters `ABCDGHJLPRSTW`, either case. The checksum is two hexadecimal
    /// digits, either case, of the low byte of the sum of the key's upper-case characters.
    ///
    /// ```swift
    /// GameClient.isValidCDKey(String(repeating: " ", count: 16), checksum: nil)  // false
    /// ```
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - checksum: The two-digit checksum, or `nil` to check only the characters.
    /// - Returns: Whether the key is valid.
    static func isValidCDKey(_ key: String, checksum: String?) -> Bool {
        let bytes = Array(key.gameBytes)
        guard bytes.count == 16 else { return false }
        if let checksum, checksum.gameBytes.count != 2 { return false }
        let allowed = Set("237ABCDGHJLPRSTW".utf8)
        var sum: UInt8 = 0
        for byte in bytes {
            let upper = (0x61...0x7A).contains(byte) ? byte - 32 : byte
            guard allowed.contains(upper) else { return false }
            sum &+= upper
        }
        guard let checksum else { return true }
        return sum.paddedHexadecimal.matchesIgnoringCase(checksum)
    }
}

extension UInt8 {
    /// The byte as two lower-case hexadecimal digits, as `%02x` writes it.
    fileprivate var paddedHexadecimal: String {
        let digits = String(self, radix: 16)
        return digits.count == 1 ? "0" + digits : digits
    }
}
