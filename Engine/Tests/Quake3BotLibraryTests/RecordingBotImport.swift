// SPDX-License-Identifier: GPL-2.0-or-later

import Quake3BotLibrary
import Quake3Foundation

/// An import for the bot library that records what the library prints and the commands it runs for bots, and
/// answers every question about the world with nothing.
///
/// ```swift
/// let world = RecordingBotImport()
/// library.actions.say(client: 1, "hi", in: world)
/// world.commands  // [(1, "say hi")]
/// ```
final class RecordingBotImport: BotLibraryImport {
    /// What the library printed, each with its kind, in order.
    private(set) var prints: [(kind: BotPrintKind, text: String)] = []

    /// The commands the library ran, each with the bot's client number, in order.
    private(set) var commands: [(client: Int32, text: String)] = []

    /// Records a print.
    ///
    /// - Parameters:
    ///   - kind: The kind of message.
    ///   - text: The text.
    func print(_ kind: BotPrintKind, _ text: String) { prints.append((kind, text)) }

    /// Returns a trace that hit nothing and stopped at `end`.
    ///
    /// - Parameters:
    ///   - start: Where the box starts.
    ///   - mins: The box's lowest corner.
    ///   - maxs: The box's highest corner.
    ///   - end: Where the box ends.
    ///   - passEntity: The entity that moves.
    ///   - contentMask: The contents that stop the box.
    /// - Returns: The trace.
    func trace(
        from start: Vector3, mins: Vector3, maxs: Vector3, to end: Vector3, passEntity: Int32, contentMask: Int32
    ) -> BotTrace {
        BotTrace(
            allSolid: false, startSolid: false, fraction: 1, endPosition: end,
            plane: Plane(normal: Vector3(0, 0, 1), distance: 0), surfaceFlags: 0, entity: 1023)
    }

    /// Returns a trace that hit nothing and stopped at `end`.
    ///
    /// - Parameters:
    ///   - start: Where the box starts.
    ///   - mins: The box's lowest corner.
    ///   - maxs: The box's highest corner.
    ///   - end: Where the box ends.
    ///   - entity: The entity.
    ///   - contentMask: The contents that stop the box.
    /// - Returns: The trace.
    func entityTrace(
        from start: Vector3, mins: Vector3, maxs: Vector3, to end: Vector3, entity: Int32, contentMask: Int32
    ) -> BotTrace {
        trace(from: start, mins: mins, maxs: maxs, to: end, passEntity: entity, contentMask: contentMask)
    }

    /// Returns empty contents.
    ///
    /// - Parameter point: The point.
    /// - Returns: 0.
    func pointContents(at point: Vector3) -> Int32 { 0 }

    /// Returns that every point sees every other.
    ///
    /// - Parameters:
    ///   - first: One point.
    ///   - second: The other.
    /// - Returns: `true`.
    func isInPotentiallyVisibleSet(_ first: Vector3, _ second: Vector3) -> Bool { true }

    /// Empty entity text.
    var entityText: String { "" }

    /// Returns an empty box.
    ///
    /// - Parameters:
    ///   - model: The model's number.
    ///   - angles: The model's angles.
    /// - Returns: Zeros.
    func modelBounds(model: Int32, angles: Vector3) -> (mins: Vector3, maxs: Vector3, origin: Vector3) {
        (Vector3(), Vector3(), Vector3())
    }

    /// Records a command.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - command: The command.
    func clientCommand(client: Int32, _ command: String) { commands.append((client, command)) }
}
