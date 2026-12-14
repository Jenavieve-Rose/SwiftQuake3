// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// Players in messages.
extension MessageWriter {
    /// Writes what changed in a player since a state the other side has (`MSG_WriteDeltaPlayerstate`, `msg.c`).
    ///
    /// ```swift
    /// message.write(player, from: acknowledged ?? PlayerState())
    /// ```
    ///
    /// - Parameters:
    ///   - player: The new state.
    ///   - previous: The state the other side has.
    public mutating func write(_ player: PlayerState, from previous: PlayerState) {
        let changeCount = PlayerState.fields.changeCount(of: player, from: previous)
        writeChanges(PlayerState.fields, of: player, from: previous, changeCount: changeCount) { message, field in
            switch field {
            case .integer(let path, let width), .signed(let path, let width):
                message.write(player[keyPath: path], width: width)
            case .float(let path): message.writeFloatField(player[keyPath: path])
            }
        }
        writeArrays(of: player, from: previous)
    }

    /// Writes the entries of the four arrays that changed, after a bit that says whether any did.
    ///
    /// - Parameters:
    ///   - player: The new state.
    ///   - previous: The state the other side has.
    private mutating func writeArrays(of player: PlayerState, from previous: PlayerState) {
        let changes = PlayerState.arrays.map { array in
            let (new, old) = (player[keyPath: array.path], previous[keyPath: array.path])
            return new.indices.filter { new[$0] != old[$0] }
        }
        write(changes.contains { !$0.isEmpty })
        guard changes.contains(where: { !$0.isEmpty }) else { return }
        for (array, changed) in zip(PlayerState.arrays, changes) {
            write(!changed.isEmpty)
            guard !changed.isEmpty else { continue }
            write(changed.reduce(UInt16(0)) { $0 | 1 << UInt16($1) })
            for index in changed { write(player[keyPath: array.path][index], width: array.width) }
        }
    }
}

extension MessageReader {
    /// Reads what changed in a player (`MSG_ReadDeltaPlayerstate`, `msg.c`).
    ///
    /// ```swift
    /// let player = try message.readPlayer(from: previous.player)
    /// ```
    ///
    /// - Parameter previous: The state that the server knows this side has.
    /// - Returns: The new state.
    /// - Throws: ``MalformedDataError`` when the message ends first or makes no sense.
    public mutating func readPlayer(from previous: PlayerState) throws(MalformedDataError) -> PlayerState {
        var player = previous
        try readChanges(PlayerState.fields, in: &player) { message, field throws(MalformedDataError) in
            switch field {
            case .integer(_, let width): UInt32(bitPattern: try message.read(width: width))
            case .signed(_, let width): UInt32(bitPattern: try message.readSigned(width: width))
            case .float: try message.readFloatField().bitPattern
            }
        }
        guard try readBit() else { return player }
        for array in PlayerState.arrays where try readBit() {
            let changed: UInt16 = try read()
            for index in 0..<16 where changed >> UInt16(index) & 1 == 1 {
                player[keyPath: array.path][index] = try readSigned(width: array.width)
            }
        }
        return player
    }
}
