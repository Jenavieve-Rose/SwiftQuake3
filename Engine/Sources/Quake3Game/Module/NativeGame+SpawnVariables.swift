// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The most keys an entity of the map can have (`MAX_SPAWN_VARS`).
    static let spawnVariableLimit = 64

    /// The most bytes its keys and values can take, each with a terminating zero (`MAX_SPAWN_VARS_CHARS`).
    static let spawnVariableByteLimit = 4096

    /// The longest word the engine hands the module, its terminating zero included (`MAX_TOKEN_CHARS`).
    static let tokenCapacity = 1024

    /// Reads the next entity of the map's text into the level's spawn variables (`G_ParseSpawnVars`, `g_spawn.c`).
    ///
    /// - Returns: `true` if there was one; `false` at the end of the text.
    /// - Throws: `EngineError.drop` when the text is malformed or the entity has too many keys or bytes.
    mutating func parseSpawnVariables() throws(EngineError) -> Bool {
        level.spawnVariables = []
        level.spawnVariableByteCount = 0
        guard let opening = entityToken() else { return false }
        guard opening.gameBytes.first == UInt8(ascii: "{") else {
            throw .drop(QVMFormat.format("G_ParseSpawnVars: found %s when expecting {", .string(opening)))
        }
        while true {
            guard let key = entityToken() else { throw .drop("G_ParseSpawnVars: EOF without closing brace") }
            if key.gameBytes.first == UInt8(ascii: "}") { break }
            guard let value = entityToken() else { throw .drop("G_ParseSpawnVars: EOF without closing brace") }
            if value.gameBytes.first == UInt8(ascii: "}") {
                throw .drop("G_ParseSpawnVars: closing brace without data")
            }
            guard level.spawnVariables.count != Self.spawnVariableLimit else {
                throw .drop("G_ParseSpawnVars: MAX_SPAWN_VARS")
            }
            try addSpawnVariableBytes(of: key)
            try addSpawnVariableBytes(of: value)
            level.spawnVariables.append((key, value))
        }
        return true
    }

    /// Returns the next word of the map's text, cut to the module's buffer, or `nil` at its end
    /// (`trap_GetEntityToken`).
    ///
    /// - Returns: The word.
    private func entityToken() -> String? {
        services.entityToken().map { String(gameBytes: $0.gameBytes.prefix(Self.tokenCapacity - 1)) }
    }

    /// Counts the bytes a key or value takes in the level's spawn buffer (`G_AddSpawnVarToken`, `g_spawn.c`).
    ///
    /// - Parameter text: The key or value.
    /// - Throws: `EngineError.drop` when the buffer is full.
    private mutating func addSpawnVariableBytes(of text: String) throws(EngineError) {
        let count = text.gameBytes.count
        guard level.spawnVariableByteCount + count + 1 <= Self.spawnVariableByteLimit else {
            throw .drop("G_AddSpawnVarToken: MAX_SPAWN_CHARS")
        }
        level.spawnVariableByteCount += count + 1
    }

    /// Returns the value of a key of the entity being spawned (`G_SpawnString`, `g_spawn.c`).
    ///
    /// Keys are compared ignoring case, and the first match wins.
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - defaultValue: The value when the entity has no such key.
    /// - Returns: The value, and whether the entity had the key.
    func spawnString(_ key: String, default defaultValue: String?) -> (value: String?, isPresent: Bool) {
        for variable in level.spawnVariables where variable.key.matchesIgnoringCase(key) {
            return (variable.value, true)
        }
        return (defaultValue, false)
    }

    /// Returns the value of a key as a whole number (`G_SpawnInt`, `g_spawn.c`).
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - defaultValue: The value, as text, when the entity has no such key.
    /// - Returns: The number, read as `atoi` reads it.
    func spawnInteger(_ key: String, default defaultValue: String) -> Int32 {
        QVMLibrary.integer(from: spawnString(key, default: defaultValue).value ?? "")
    }

    /// Returns the value of a key as a number (`G_SpawnFloat`, `g_spawn.c`).
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - defaultValue: The value, as text, when the entity has no such key.
    /// - Returns: The number, read as `atof` reads it.
    func spawnFloat(_ key: String, default defaultValue: String) -> Float {
        QVMLibrary.float(from: spawnString(key, default: defaultValue).value ?? "")
    }

    /// Reserves bytes of the module's 256 KB pool (`G_Alloc`, `g_mem.c`).
    ///
    /// The native module keeps its text as Swift values, but counts what id's pool would hold, so that it runs
    /// out where id's does. Each allocation is rounded up to 32 bytes.
    ///
    /// - Parameter size: The number of bytes.
    /// - Throws: `EngineError.drop` when the pool is full.
    mutating func allocate(_ size: Int) throws(EngineError) {
        let rounded = (size + 31) & ~31
        if variable(.debugAllocation).integer != 0 {
            let left = Self.poolSize - allocatedBytes - rounded
            print("G_Alloc of %i bytes (%i left)\n", .integer(Int32(size)), .integer(Int32(left)))
        }
        guard allocatedBytes + size <= Self.poolSize else {
            throw .drop(QVMFormat.format("G_Alloc: failed on allocation of %i bytes\n", .integer(Int32(size))))
        }
        allocatedBytes += rounded
    }

    /// Returns a copy of a map's text with `\n` turned into a line break (`G_NewString`, `g_spawn.c`).
    ///
    /// A backslash followed by anything else becomes a backslash and the byte after it is dropped, as in id's loop.
    ///
    /// - Parameter text: The text.
    /// - Returns: The copy.
    /// - Throws: `EngineError.drop` when the module's pool is full.
    mutating func newString(_ text: String) throws(EngineError) -> String {
        let bytes = text.gameBytes
        try allocate(bytes.count + 1)
        var copy: [UInt8] = []
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "\\") {
                index += 1
                copy.append(index < bytes.count && bytes[index] == UInt8(ascii: "n") ? 0x0a : UInt8(ascii: "\\"))
            } else {
                copy.append(bytes[index])
            }
            index += 1
        }
        return String(gameBytes: copy)
    }
}
