// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Networking

/// Reads the first message of a demo that came with the game, the only one from id's own servers (T6.7).
///
/// The capture has sizes and CRC-32s, so it holds nothing of the demo.
@Suite("Retail game state", .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
struct RetailGameStateTests {
    /// A configuration string or an entity's baseline.
    private enum Entry {
        /// A configuration string and its index.
        case configurationString(index: Int16, text: String)

        /// An entity's first state.
        case baseline(EntityState)
    }

    /// Returns the first message of a demo.
    ///
    /// - Parameter path: The demo's path in the game's archives.
    /// - Returns: The message's number and its bytes.
    /// - Throws: An error when no archive has a whole one.
    private static func firstMessage(of path: String) throws -> (sequence: Int32, bytes: [UInt8]) {
        let workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        var reader = BinaryReader(try #require(try files.contents(of: path)), file: path)
        let sequence = try reader.read(Int32.self)
        return (sequence, try reader.readBytes(Int(try reader.read(Int32.self))))
    }

    @Test("The demo's game state has id's strings and baselines, and is written back to the same bytes")
    func matchesReference() throws {
        let step = try #require(try ReferenceTrace(named: "retail-game-state.txt").steps.first)
        let (sequence, bytes) = try Self.firstMessage(of: step.field(0))
        var reader = MessageReader(bytes)
        let acknowledged: Int32 = try reader.read()
        var rows = [["message", "\(sequence)", "\(bytes.count)", "\(acknowledged)"]]
        let kind: UInt8 = try reader.read()
        let command: Int32 = try reader.read()
        rows.append(["start", "\(kind)", "\(command)"])
        #expect(ServerMessageKind(rawValue: kind) == .gameState)
        let entries = try Self.entries(from: &reader)
        rows += entries.map(Self.row)
        let ending: (client: Int32, feed: Int32, end: UInt8) = (try reader.read(), try reader.read(), try reader.read())
        rows.append(["client", "\(ending.client)", "\(ending.feed)", "\(ending.end)", "\(reader.bitPosition)"])
        #expect(rows == step.rows)

        var writer = MessageWriter()
        writer.write(acknowledged)
        writer.write(kind)
        writer.write(command)
        for entry in entries { Self.write(entry, to: &writer) }
        writer.write(ServerMessageKind.end.rawValue)
        writer.write(ending.client)
        writer.write(ending.feed)
        writer.write(ending.end)
        #expect(try writer.finished() == bytes)
    }

    /// Reads the strings and baselines up to the end of their list.
    ///
    /// - Parameter reader: A reader at the first.
    /// - Returns: The entries in order.
    /// - Throws: ``MalformedDataError`` when the message makes no sense.
    private static func entries(from reader: inout MessageReader) throws -> [Entry] {
        var entries: [Entry] = []
        while true {
            switch ServerMessageKind(rawValue: try reader.read()) {
            case .configurationString:
                let index: Int16 = try reader.read()
                entries.append(.configurationString(index: index, text: reader.readText(limit: .big)))
            case .baseline:
                let number = try reader.readEntityNumber()
                entries.append(
                    .baseline(try #require(try reader.readEntity(number: number, from: EntityState()))))
            case .end: return entries
            default: throw reader.malformed("a part that isn't in game states")
            }
        }
    }

    /// Returns the capture's row for an entry.
    ///
    /// - Parameter entry: The entry.
    /// - Returns: The row.
    private static func row(of entry: Entry) -> [String] {
        switch entry {
        case .configurationString(let index, let text):
            return ["configstring", "\(index)", "\(text.gameBytes.count)", text.gameBytes.checksum]
        case .baseline(let entity):
            var writer = ByteWriter()
            for word in StructureLayout.entity { writer.write(word.bits(of: entity)) }
            return ["baseline", "\(entity.number)", writer.bytes.checksum]
        }
    }

    /// Writes an entry as a server does.
    ///
    /// - Parameters:
    ///   - entry: The entry.
    ///   - writer: The message.
    private static func write(_ entry: Entry, to writer: inout MessageWriter) {
        switch entry {
        case .configurationString(let index, let text):
            writer.write(ServerMessageKind.configurationString.rawValue)
            writer.write(index)
            writer.write(text, limit: .big)
        case .baseline(let entity):
            writer.write(ServerMessageKind.baseline.rawValue)
            writer.write(entity, from: EntityState(), isForced: true)
        }
    }
}
