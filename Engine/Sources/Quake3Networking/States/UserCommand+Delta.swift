// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// One value of a command that is sent between machines, and how.
///
/// The table ``UserCommand/fields`` drives both directions. Each value goes through `Int32`, as id's does.
struct UserCommandField: Sendable {
    /// The number of bits in a message.
    let width: Int

    /// Returns the value.
    let value: @Sendable (UserCommand) -> Int32

    /// Changes the value, keeping the bits that fit.
    let set: @Sendable (inout UserCommand, Int32) -> Void

    /// Creates a field.
    ///
    /// - Parameters:
    ///   - path: Where the value is.
    ///   - width: The number of bits in a message.
    init<Value: FixedWidthInteger & SendableMetatype>(
        _ path: any WritableKeyPath<UserCommand, Value> & Sendable, width: Int
    ) {
        self.width = width
        value = { Int32(truncatingIfNeeded: $0[keyPath: path]) }
        set = { $0[keyPath: path] = Value(truncatingIfNeeded: $1) }
    }
}

extension UserCommand {
    /// Every value but the time, in the order of the protocol (`MSG_WriteDeltaUsercmdKey`, `msg.c`).
    static let fields = [
        UserCommandField(\.angles.x, width: 16),
        UserCommandField(\.angles.y, width: 16),
        UserCommandField(\.angles.z, width: 16),
        UserCommandField(\.forward, width: 8),
        UserCommandField(\.right, width: 8),
        UserCommandField(\.up, width: 8),
        UserCommandField(\.buttons, width: 16),
        UserCommandField(\.weapon, width: 8),
    ]
}

extension MessageWriter {
    /// Writes what changed between two commands, scrambled (`MSG_WriteDeltaUsercmdKey`, `msg.c`).
    ///
    /// ```swift
    /// message.write(command, from: previous, key: key)
    /// ```
    ///
    /// - Parameters:
    ///   - command: The new command.
    ///   - previous: The one before, which the other side has.
    ///   - key: The key from ``UserCommand/key(checksumFeed:acknowledgedMessage:lastServerCommand:)``.
    public mutating func write(_ command: UserCommand, from previous: UserCommand, key: Int32) {
        // Times wrap in id's arithmetic too; a command from before the last one counts as close.
        let elapsed = command.serverTime &- previous.serverTime
        write(elapsed < 256)
        if elapsed < 256 { write(UInt8(truncatingIfNeeded: elapsed)) } else { write(command.serverTime) }
        let isChanged = UserCommand.fields.contains { $0.value(command) != $0.value(previous) }
        write(isChanged)
        guard isChanged else { return }
        let key = key ^ command.serverTime
        for field in UserCommand.fields {
            let value = field.value(command)
            write(value != field.value(previous))
            if value != field.value(previous) { write(value ^ key, width: field.width) }
        }
    }
}

extension MessageReader {
    /// Reads what changed between two commands (`MSG_ReadDeltaUsercmdKey`, `msg.c`).
    ///
    /// ```swift
    /// let command = try message.readUserCommand(from: previous, key: key)
    /// ```
    ///
    /// - Parameters:
    ///   - previous: The command before.
    ///   - key: The key the other side used.
    /// - Returns: The new command.
    /// - Throws: ``MalformedDataError`` when the message ends first.
    public mutating func readUserCommand(
        from previous: UserCommand, key: Int32
    ) throws(MalformedDataError) -> UserCommand {
        var command = previous
        if try readBit() {
            let elapsed: UInt8 = try read()
            command.serverTime = previous.serverTime &+ Int32(elapsed)
        } else {
            command.serverTime = try read()
        }
        guard try readBit() else { return command }
        let key = key ^ command.serverTime
        for field in UserCommand.fields where try readBit() {
            // id's masks are one bit too wide, so a number of 16 bits can arrive with a 17th from the key.
            let mask = Int32(truncatingIfNeeded: (Int64(1) << Int64(field.width + 1)) - 1)
            field.set(&command, try read(width: field.width) ^ (key & mask))
        }
        return command
    }
}
