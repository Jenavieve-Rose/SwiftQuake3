// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

/// One entry of the native module's list of banned addresses (`ipFilter_t`, `g_svcmds.c`).
///
/// Each of the four bytes of an IPv4 address is either matched exactly (mask byte 255) or matched by anything
/// (mask byte 0, written `*`). The bytes are packed little-endian into words, as the bytecode reads them, so the
/// first byte of the address is the lowest byte of the word.
///
/// ```swift
/// let filter = IPFilter(mask: 0x00ff_ffff, compare: 0x0028_f6c0)  // 192.246.40.*
/// ```
struct IPFilter: Equatable, Sendable {
    /// The bytes that must match, 255 each (`mask`).
    var mask: UInt32

    /// What those bytes must be, or `0xffffffff` for a free entry (`compare`).
    var compare: UInt32

    /// The `compare` of an entry that a removed or bad address left free.
    static let free: UInt32 = 0xffff_ffff
}

extension NativeGame {
    /// The most entries the list can have (`MAX_IPFILTERS`).
    static let ipFilterLimit = 1024

    /// The longest value a variable's copy can hold, its terminating zero included (`MAX_CVAR_VALUE_STRING`).
    static let variableValueCapacity = 256

    /// Reads the banned addresses from `g_banIPs` (`G_ProcessIPBans`, `g_svcmds.c`).
    ///
    /// Each address must be followed by a space, which `UpdateIPBans` always writes; so the last word of a value
    /// that doesn't end in one is left out, as id's loop leaves it. Like id's, this cuts the module's copy of
    /// `g_banIPs` at the first space, until the next update copies the variable again.
    ///
    /// - Throws: `EngineError` when the variable can't be set.
    mutating func processIPBans() throws(EngineError) {
        let text = variable(.banIPs).text
        var words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard words.count > 1 else { return }
        words.removeLast()
        if let first = text.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).first {
            settings[GameSetting.banIPs.rawValue].text = String(first)
        }
        for word in words where !word.isEmpty {
            try addIP(word)
        }
    }

    /// Adds an address to the list and writes the list to `g_banIPs` (`AddIP`, `g_svcmds.c`).
    ///
    /// - Parameter address: The address, such as `192.246.40.*`.
    /// - Throws: `EngineError` when the variable can't be set.
    mutating func addIP(_ address: String) throws(EngineError) {
        var index = ipFilters.firstIndex { $0.compare == IPFilter.free } ?? ipFilters.count
        if index == ipFilters.count {
            guard ipFilters.count < Self.ipFilterLimit else {
                print("IP filter list is full\n")
                return
            }
            ipFilters.append(IPFilter(mask: 0, compare: 0))
            index = ipFilters.count - 1
        }
        ipFilters[index] = filter(for: address) ?? IPFilter(mask: ipFilters[index].mask, compare: IPFilter.free)
        try updateIPBans()
    }

    /// Returns the filter an address stands for, or `nil` after printing why it is bad (`StringToFilter`).
    ///
    /// - Parameter address: Up to four dot-separated numbers or `*`s.
    /// - Returns: The filter.
    func filter(for address: String) -> IPFilter? {
        let text = Array(address.gameBytes) + [0]
        var bytes: [UInt8] = [0, 0, 0, 0]
        var mask: [UInt8] = [0, 0, 0, 0]
        var place = 0
        for index in 0..<4 {
            let byte = text[place]
            if !(0x30...0x39).contains(byte) {
                guard byte == UInt8(ascii: "*") else {
                    print("Bad filter address: %s\n", .string(String(gameBytes: text[place..<(text.count - 1)])))
                    return nil
                }
                place += 1
                if text[place] == 0 { break }
                place += 1
                continue
            }
            var digits: [UInt8] = []
            while (0x30...0x39).contains(text[place]) {
                digits.append(text[place])
                place += 1
            }
            bytes[index] = UInt8(truncatingIfNeeded: QVMLibrary.integer(from: String(gameBytes: digits)))
            mask[index] = 255
            if text[place] == 0 { break }
            place += 1
        }
        return IPFilter(mask: Self.word(of: mask), compare: Self.word(of: bytes))
    }

    /// Returns whether an address may not connect (`G_FilterPacket`, `g_svcmds.c`).
    ///
    /// The address is read as up to four numbers, each wrapping at 256 and ended by any byte that isn't a digit,
    /// until a colon. With `g_filterBan` set, the addresses the filters match are banned; otherwise, all others are.
    /// id leaves the parts of a short address that it doesn't read as whatever its stack held; here they are 0.
    ///
    /// - Parameter address: The client's `ip`, such as `192.168.1.7:27960` or `localhost`.
    /// - Returns: `true` if the address is banned; otherwise, `false`.
    func isBanned(_ address: String) -> Bool {
        let text = Array(address.gameBytes) + [0]
        var bytes: [UInt8] = [0, 0, 0, 0]
        var place = 0
        var index = 0
        while text[place] != 0 && index < 4 {
            bytes[index] = 0
            while (0x30...0x39).contains(text[place]) {
                bytes[index] = bytes[index] &* 10 &+ (text[place] - 0x30)
                place += 1
            }
            if text[place] == 0 || text[place] == UInt8(ascii: ":") { break }
            index += 1
            place += 1
        }
        let word = Self.word(of: bytes)
        let isFiltering = variable(.filterBan).integer != 0
        return ipFilters.contains { word & $0.mask == $0.compare } ? isFiltering : !isFiltering
    }

    /// Writes the list to `g_banIPs`, each address followed by a space (`UpdateIPBans`, `g_svcmds.c`).
    ///
    /// - Throws: `EngineError` when the variable can't be set.
    func updateIPBans() throws(EngineError) {
        var list: [UInt8] = []
        for filter in ipFilters where filter.compare != IPFilter.free {
            var address: [UInt8] = []
            for index in 0..<4 {
                let shift = UInt32(index * 8)
                if UInt8(truncatingIfNeeded: filter.mask >> shift) != 255 {
                    address.append(UInt8(ascii: "*"))
                } else {
                    address += "\(UInt8(truncatingIfNeeded: filter.compare >> shift))".utf8
                }
                address.append(UInt8(ascii: index < 3 ? "." : " "))
            }
            guard list.count + address.count < Self.variableValueCapacity else {
                print("g_banIPs overflowed at MAX_CVAR_VALUE_STRING\n")
                break
            }
            list += address
        }
        try services.setVariable("g_banIPs", to: String(gameBytes: list))
    }

    /// Returns four bytes packed little-endian, as the bytecode reads `*(unsigned *)bytes`.
    ///
    /// - Parameter bytes: The four bytes.
    /// - Returns: The word.
    static func word(of bytes: [UInt8]) -> UInt32 {
        bytes.reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }
}
