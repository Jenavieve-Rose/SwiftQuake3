// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_goal.c (`iteminfo_t`, `iteminfo_fields`, `itemconfig_t`, `LoadItemConfig`)

public import Quake3Foundation

/// The items bots know, from the item configuration file (`itemconfig_t`).
///
/// ``load(_:capacity:precompiler:print:)`` reads it at setup. Each item names the entity class it matches in the
/// map, the model index the game gives it, its box and its respawn time.
///
/// ```swift
/// let items = ItemConfiguration.load("items.c", capacity: 256, precompiler: &precompiler, print: world.print)
/// ```
public struct ItemConfiguration: Sendable, Equatable {
    /// The items, in the file's order (`iteminfo`, `numiteminfo`).
    public var items: [ItemInformation] = []

    /// The fields of an `iteminfo` block (`iteminfo_fields`).
    static let definition = StructureDefinition<ItemInformation>(fields: [
        .string("name", \.name),
        .string("model", \.model),
        .integer("modelindex", \.modelIndex),
        .integer("type", \.type),
        .integer("index", \.index),
        .float("respawntime", \.respawnTime),
        .vector("mins", \.mins),
        .vector("maxs", \.maxs),
    ])

    /// Reads the item configuration file (`LoadItemConfig`).
    ///
    /// - Parameters:
    ///   - file: The file's path below `botfiles`.
    ///   - capacity: The most items (`max_iteminfo`).
    ///   - precompiler: The precompiler, whose base folder is set to `botfiles`.
    ///   - print: Prints a message, in id's order.
    /// - Returns: The configuration, or `nil` when the file can't be read or is wrong.
    static func load(
        _ file: String, capacity: Int, precompiler: inout Precompiler, print: (BotPrintKind, String) -> Void
    ) -> ItemConfiguration? {
        precompiler.environment.baseFolder = "botfiles"
        guard var source = precompiler.loadSource(file) else {
            print(.error, "counldn't load \(file)\n")
            return nil
        }
        defer { for message in source.takeMessages() { print(message.kind, message.text) } }
        var configuration = ItemConfiguration()
        var token = ScriptToken()
        while source.readToken(into: &token) {
            guard token.text == "iteminfo" else {
                source.error("unknown definition \(token.text)\n")
                return nil
            }
            guard configuration.items.count < capacity else {
                source.error("more than \(capacity) item info defined\n")
                return nil
            }
            var item = ItemInformation()
            guard source.expectToken(of: .string, subtype: 0, into: &token) else { return nil }
            item.className = String(gameBytes: token.text.withoutDoubleQuotes.gameBytes.prefix(31))
            guard source.readStructure(definition, into: &item) else { return nil }
            item.number = Int32(configuration.items.count)
            configuration.items.append(item)
        }
        for message in source.takeMessages() { print(message.kind, message.text) }
        if configuration.items.isEmpty { print(.warning, "no item info loaded\n") }
        print(.message, "loaded \(file)\n")
        return configuration
    }
}

/// One item bots know (`iteminfo_t`).
public struct ItemInformation: Sendable, Equatable {
    /// The entity class the item matches in the map, at most 31 bytes (`classname`).
    public var className = ""

    /// The item's name, as goals and chats give it (`name`).
    public var name = ""

    /// The item's model (`model`).
    public var model = ""

    /// The model index the game gives the item's entity (`modelindex`).
    public var modelIndex: Int32 = 0

    /// The item's type (`type`).
    public var type: Int32 = 0

    /// The item's place in the inventory (`index`).
    public var index: Int32 = 0

    /// The seconds before the item comes back, which a bot avoids it for (`respawntime`).
    public var respawnTime: Float = 0

    /// The item's box's lower corner (`mins`).
    public var mins = Vector3.zero

    /// The item's box's upper corner (`maxs`).
    public var maxs = Vector3.zero

    /// The item's index in the configuration (`number`).
    public var number: Int32 = 0
}
