// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// Entities in messages.
extension MessageWriter {
    /// The number of bits of an entity's number (`GENTITYNUM_BITS`, `q_shared.h`).
    public static let entityNumberWidth = 10

    /// Writes what changed in an entity since a state the other side has (`MSG_WriteDeltaEntity`, `msg.c`).
    ///
    /// ```swift
    /// message.write(entity, from: baseline)
    /// ```
    ///
    /// - Parameters:
    ///   - entity: The new state.
    ///   - previous: The state the other side has.
    ///   - isForced: `true` to write the entity's number even when nothing changed; `false` to write nothing then.
    public mutating func write(_ entity: EntityState, from previous: EntityState, isForced: Bool = false) {
        guard 0..<Int32(EntityState.maximumCount) ~= entity.number else {
            return fail(.badEntityNumber(entity.number))
        }
        let changeCount = EntityState.fields.changeCount(of: entity, from: previous)
        guard changeCount > 0 || isForced else { return }
        write(entity.number, width: Self.entityNumberWidth)
        write(false)
        write(changeCount > 0)
        guard changeCount > 0 else { return }
        writeChanges(EntityState.fields, of: entity, from: previous, changeCount: changeCount) { message, field in
            message.writeEntityField(field, of: entity)
        }
    }

    /// Writes that an entity is gone (`MSG_WriteDeltaEntity` without a new state).
    ///
    /// ```swift
    /// message.writeRemoval(ofEntity: entity.number)
    /// ```
    ///
    /// - Parameter number: The entity's number.
    public mutating func writeRemoval(ofEntity number: Int32) {
        write(number, width: Self.entityNumberWidth)
        write(true)
    }

    /// Writes one value, with a bit before it that says whether it is zero.
    ///
    /// - Parameters:
    ///   - field: The field.
    ///   - entity: The state with the value.
    private mutating func writeEntityField(_ field: StateField<EntityState>, of entity: EntityState) {
        switch field {
        case .integer(let path, let width), .signed(let path, let width):
            let value = entity[keyPath: path]
            write(value != 0)
            if value != 0 { write(value, width: width) }
        case .float(let path):
            let value = entity[keyPath: path]
            write(value != 0)
            if value != 0 { writeFloatField(value) }
        }
    }
}

extension MessageReader {
    /// Reads the number that starts an entity's changes.
    ///
    /// - Returns: The number, 0 to 1023. The last is never an entity: it ends a list.
    /// - Throws: ``MalformedDataError`` when the message ends first.
    public mutating func readEntityNumber() throws(MalformedDataError) -> Int32 {
        try read(width: MessageWriter.entityNumberWidth)
    }

    /// Reads what changed in an entity, after its number (`MSG_ReadDeltaEntity`, `msg.c`).
    ///
    /// ```swift
    /// let number = try message.readEntityNumber()
    /// let entity = try message.readEntity(number: number, from: baselines[Int(number)])
    /// ```
    ///
    /// - Parameters:
    ///   - number: The entity's number.
    ///   - previous: The state that the server knows this side has.
    /// - Returns: The new state, or `nil` when the entity is gone.
    /// - Throws: ``MalformedDataError`` when the message ends first or makes no sense.
    public mutating func readEntity(
        number: Int32, from previous: EntityState
    ) throws(MalformedDataError) -> EntityState? {
        if try readBit() { return nil }
        var entity = previous
        entity.number = number
        guard try readBit() else { return entity }
        try readChanges(EntityState.fields, in: &entity) { message, field throws(MalformedDataError) in
            try message.readEntityField(field)
        }
        return entity
    }

    /// Reads one value after the bit that says whether it is zero.
    ///
    /// - Parameter field: The field.
    /// - Returns: The value's bits.
    /// - Throws: ``MalformedDataError`` when the message ends first.
    private mutating func readEntityField(_ field: StateField<EntityState>) throws(MalformedDataError) -> UInt32 {
        guard try readBit() else { return 0 }
        return switch field {
        case .integer(_, let width): UInt32(bitPattern: try read(width: width))
        case .signed(_, let width): UInt32(bitPattern: try readSigned(width: width))
        case .float: try readFloatField().bitPattern
        }
    }
}
