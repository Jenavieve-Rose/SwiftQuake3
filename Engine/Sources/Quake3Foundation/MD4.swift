// SPDX-License-Identifier: GPL-2.0-or-later
//
// Derived from the RSA Data Security, Inc. MD4 Message-Digest Algorithm (qcommon/md4.c), whose notice asks
// to be kept:
//
// Copyright (C) 1990-2, RSA Data Security, Inc. All rights reserved.
//
// License to copy and use this software is granted provided that it is identified as the RSA Data Security,
// Inc. MD4 Message-Digest Algorithm in all material mentioning or referencing this software or this function.
// License is also granted to make and use derivative works provided that such works are identified as derived
// from the RSA Data Security, Inc. MD4 Message-Digest Algorithm in all material mentioning or referencing the
// derived work. RSA Data Security, Inc. makes no representations concerning either the merchantability of
// this software or the suitability of this software for any particular purpose. It is provided as is without
// express or implied warranty of any kind.

/// The MD4 message digest of RFC 1320.
///
/// It is derived from the RSA Data Security, Inc. MD4 Message-Digest Algorithm.
/// The game identifies archives and maps by it through ``BlockChecksum``. It has long been broken as a
/// security measure and is here only because the network protocol depends on it. It has no cases because it is
/// never instantiated.
///
/// ```swift
/// let digest = MD4.digest(of: Array("abc".utf8))  // A4 48 01 7A …
/// ```
public enum MD4 {
    /// Returns the digest of a message.
    ///
    /// ```swift
    /// MD4.digest(of: []).count  // 16
    /// ```
    ///
    /// - Parameter message: The bytes to digest.
    /// - Returns: The digest's 16 bytes.
    /// - Complexity: O(*n*), where *n* is the length of `message`.
    public static func digest(of message: [UInt8]) -> [UInt8] {
        state(after: message).flatMap { word in (0..<4).map { UInt8(truncatingIfNeeded: word >> (8 * $0)) } }
    }

    /// Returns the four words of state left after a message and its padding.
    ///
    /// - Parameter message: The bytes to digest.
    /// - Returns: The words A, B, C and D, whose little-endian bytes are the digest.
    static func state(after message: [UInt8]) -> [UInt32] {
        var state: [UInt32] = [0x6745_2301, 0xEFCD_AB89, 0x98BA_DCFE, 0x1032_5476]
        let wholeBlocks = message.count / 64 * 64
        for start in stride(from: 0, to: wholeBlocks, by: 64) {
            absorb(message[start..<(start + 64)], into: &state)
        }
        // The rest, a one bit, zeros, then the message's length in bits as 64 bits.
        var tail = Array(message[wholeBlocks...]) + [0x80]
        while tail.count % 64 != 56 { tail.append(0) }
        let bitCount = UInt64(message.count) * 8
        tail += (0..<8).map { UInt8(truncatingIfNeeded: bitCount >> (8 * $0)) }
        for start in stride(from: 0, to: tail.count, by: 64) {
            absorb(tail[start..<(start + 64)], into: &state)
        }
        return state
    }

    /// One of the algorithm's three rounds of sixteen steps.
    private struct Round {
        /// The order in which the steps take the block's words.
        let order: [Int]

        /// The four rotations the steps cycle through.
        let shifts: [UInt32]

        /// The constant added in every step.
        let constant: UInt32

        /// The function that mixes three words of state.
        let mix: @Sendable (UInt32, UInt32, UInt32) -> UInt32
    }

    /// The three rounds, in order.
    private static let rounds = [
        Round(order: Array(0..<16), shifts: [3, 7, 11, 19], constant: 0) { ($0 & $1) | (~$0 & $2) },
        Round(
            order: [0, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15], shifts: [3, 5, 9, 13],
            constant: 0x5A82_7999
        ) { ($0 & $1) | ($0 & $2) | ($1 & $2) },
        Round(
            order: [0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15], shifts: [3, 9, 11, 15],
            constant: 0x6ED9_EBA1
        ) { $0 ^ $1 ^ $2 },
    ]

    /// Mixes one block into the state (`MD4Transform`).
    ///
    /// - Parameters:
    ///   - block: The block's 64 bytes.
    ///   - state: The four words of state to update.
    private static func absorb(_ block: ArraySlice<UInt8>, into state: inout [UInt32]) {
        let words = (0..<16).map { index in
            (0..<4).reduce(UInt32(0)) { $0 | UInt32(block[block.startIndex + index * 4 + $1]) << (8 * $1) }
        }
        var (a, b, c, d) = (state[0], state[1], state[2], state[3])
        for round in rounds {
            for (step, word) in round.order.enumerated() {
                let sum = a &+ round.mix(b, c, d) &+ words[word] &+ round.constant
                let shift = round.shifts[step % 4]
                (a, b, c, d) = (d, (sum << shift) | (sum >> (32 - shift)), b, c)
            }
        }
        state[0] &+= a
        state[1] &+= b
        state[2] &+= c
        state[3] &+= d
    }
}

/// The game's 32-bit checksum of a block of data, folded from an ``MD4`` digest (`md4.c`).
///
/// Pure servers compare archives by it, and clients prove which archives they use with the keyed form. It has
/// no cases because it is never instantiated.
///
/// ```swift
/// let mapChecksum = BlockChecksum.checksum(of: mapBytes)
/// ```
public enum BlockChecksum {
    /// Returns the checksum of a block (`Com_BlockChecksum`).
    ///
    /// ```swift
    /// BlockChecksum.checksum(of: [0])  // 0x45B7459C
    /// ```
    ///
    /// - Parameter bytes: The block.
    /// - Returns: The digest's four little-endian words, combined with exclusive or.
    /// - Complexity: O(*n*), where *n* is the length of `bytes`.
    public static func checksum(of bytes: [UInt8]) -> UInt32 {
        MD4.state(after: bytes).reduce(0, ^)
    }

    /// Returns the checksum of a block with a key in front of it (`Com_BlockChecksumKey`).
    ///
    /// ```swift
    /// BlockChecksum.checksum(of: [0], key: 1)  // 0x9026D620
    /// ```
    ///
    /// - Parameters:
    ///   - bytes: The block.
    ///   - key: The key, which a server picks for each map it starts.
    /// - Returns: The checksum of the key's four little-endian bytes followed by the block.
    /// - Complexity: O(*n*), where *n* is the length of `bytes`.
    public static func checksum(of bytes: [UInt8], key: Int32) -> UInt32 {
        var writer = ByteWriter()
        writer.write(key)
        return checksum(of: writer.bytes + bytes)
    }
}
