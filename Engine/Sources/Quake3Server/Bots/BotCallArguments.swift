// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_game.c (`args[n]`, `VMA(n)`, `VMF(n)` in the bot library's cases)

import Quake3Foundation
import Quake3VM

/// The argument words of one of the bot library's calls, read only as the call's signature says
/// (`SV_GameSystemCalls`, `sv_game.c`).
///
/// Bytecode has no types: a handler decides what each word is. This wrapper holds the handler to the kinds id's
/// code reads for the call (``BotLibraryCall/signature``), so that a handler can't read a word id's doesn't or
/// read one as the wrong kind; T14.7 checks every signature against id's source. Words are numbered from 1, as
/// `args[n]` numbers them.
///
/// ```swift
/// let words = BotCallArguments(call, arguments)
/// let client = try words.integer(1, in: machine.memory)
/// let text = try words.string(2, in: machine.memory)
/// ```
struct BotCallArguments {
    /// The call, whose signature limits the reads.
    let call: BotLibraryCall

    /// The words as the machine passed them.
    private let words: SystemCallArguments

    /// The call's signature as bytes, one for each word.
    private let kinds: [UInt8]

    /// Creates the reader of a call's words.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - words: Its words.
    init(_ call: BotLibraryCall, _ words: SystemCallArguments) {
        self.call = call
        self.words = words
        kinds = Array(call.signature.utf8)
    }

    /// Returns the position of a word in the machine's arguments after checking that the call reads it as a kind.
    ///
    /// - Parameters:
    ///   - index: The word's number, from 1.
    ///   - kind: The kind's letter.
    /// - Returns: The position, from 0.
    /// - Throws: `VMError.Reason.host` with a drop when id's code doesn't read the word as that kind.
    private func position(_ index: Int, as kind: Character) throws(VMError.Reason) -> Int {
        guard kinds.indices.contains(index - 1), kinds[index - 1] == kind.asciiValue else {
            throw .host(.drop("Bot library call \(call.number) reads its argument \(index) as \(kind)"))
        }
        return index - 1
    }

    /// Returns a word as an integer (`args[n]`).
    ///
    /// - Parameters:
    ///   - index: The word's number, from 1.
    ///   - memory: The module's memory.
    /// - Returns: The integer.
    /// - Throws: `VMError.Reason.host` when the call's signature has no integer there.
    func integer(_ index: Int, in memory: borrowing VMMemory) throws(VMError.Reason) -> Int32 {
        words.integer(try position(index, as: "i"), in: memory)
    }

    /// Returns a word as a float (`VMF(n)`).
    ///
    /// - Parameters:
    ///   - index: The word's number, from 1.
    ///   - memory: The module's memory.
    /// - Returns: The number.
    /// - Throws: `VMError.Reason.host` when the call's signature has no float there.
    func float(_ index: Int, in memory: borrowing VMMemory) throws(VMError.Reason) -> Float {
        words.float(try position(index, as: "f"), in: memory)
    }

    /// Returns a word as an address (`VMA(n)`).
    ///
    /// - Parameters:
    ///   - index: The word's number, from 1.
    ///   - memory: The module's memory.
    /// - Returns: The address, which the memory checks when it is used.
    /// - Throws: `VMError.Reason.host` when the call's signature has no address there, and
    ///   `VMError.Reason.invalidAddress` for a null pointer.
    func address(_ index: Int, in memory: borrowing VMMemory) throws(VMError.Reason) -> VMAddress {
        try words.address(try position(index, as: "a"), in: memory)
    }

    /// Returns the text a word points to (`VMA(n)` read as `char *`).
    ///
    /// - Parameters:
    ///   - index: The word's number, from 1.
    ///   - memory: The module's memory.
    /// - Returns: The text.
    /// - Throws: `VMError.Reason.host` when the call's signature has no address there, and
    ///   `VMError.Reason.invalidAddress` for a null pointer or text without an end.
    func string(_ index: Int, in memory: borrowing VMMemory) throws(VMError.Reason) -> String {
        try memory.string(at: try address(index, in: memory))
    }

    /// Returns a word as an address, or `nil` for a null pointer (`VMA(n)` where id's library accepts `NULL`).
    ///
    /// - Parameters:
    ///   - index: The word's number, from 1.
    ///   - memory: The module's memory.
    /// - Returns: The address, which the memory checks when it is used, or `nil`.
    /// - Throws: `VMError.Reason.host` when the call's signature has no address there.
    func optionalAddress(_ index: Int, in memory: borrowing VMMemory) throws(VMError.Reason) -> VMAddress? {
        words.optionalAddress(try position(index, as: "a"), in: memory)
    }

    /// Returns the text a word points to, or `nil` for a null pointer (`VMA(n)` read as a `char *` that may be
    /// `NULL`, as the chat calls' variables are).
    ///
    /// - Parameters:
    ///   - index: The word's number, from 1.
    ///   - memory: The module's memory.
    /// - Returns: The text, or `nil`.
    /// - Throws: `VMError.Reason.host` when the call's signature has no address there, and
    ///   `VMError.Reason.invalidAddress` for text without an end.
    func optionalString(_ index: Int, in memory: borrowing VMMemory) throws(VMError.Reason) -> String? {
        guard let address = words.optionalAddress(try position(index, as: "a"), in: memory) else { return nil }
        return try memory.string(at: address)
    }

    /// Returns the vector a word points to (`VMA(n)` read as `vec3_t`).
    ///
    /// - Parameters:
    ///   - index: The word's number, from 1.
    ///   - memory: The module's memory.
    /// - Returns: The vector.
    /// - Throws: `VMError.Reason.host` when the call's signature has no address there, and
    ///   `VMError.Reason.invalidAddress` when the vector isn't in the memory.
    func vector(_ index: Int, in memory: borrowing VMMemory) throws(VMError.Reason) -> Vector3 {
        try memory.vector(at: try address(index, in: memory))
    }
}
