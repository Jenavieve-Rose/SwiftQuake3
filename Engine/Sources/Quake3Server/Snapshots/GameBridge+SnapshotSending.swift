// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

extension GameBridge {
    /// Sends the results of a round in client order: each fragment, and each snapshot that isn't a bot's
    /// (`SV_SendClientMessages` and `SV_SendClientSnapshot`, `sv_snapshot.c`).
    ///
    /// Each client's frame is stored, the notes from encoding are printed, its reliable commands count as sent, and
    /// its message goes out. A message that overflowed is replaced by an empty one with a warning, as id's is.
    ///
    /// - Parameters:
    ///   - batch: The round's plans and scene.
    ///   - frames: Each snapshot job's numbered snapshot, in the jobs' order.
    ///   - messages: The encoded messages of ``GameBridge/encodingInputs(_:)``, in the same order.
    /// - Throws: The first failure in client order, after the clients before it are sent their messages; and
    ///   `EngineError.drop` when a message fails other than by overflowing.
    func applySnapshots(
        _ batch: SnapshotBatch, frames: [Result<NumberedSnapshot, EngineError>], messages: [EncodedSnapshot]
    ) throws(EngineError) {
        var frameIndex = 0
        var messageIndex = 0
        var isMendReported = false
        for plan in batch.plans {
            switch plan {
            case .fragment(let client):
                let channel = clients[client].channel.channel
                let wait = rateMsec(of: client, messageSize: Int32(clamping: channel.unsentByteCount))
                clients[client].nextSnapshotTime = time &+ wait
                transmitNextFragment(to: client)
            case .failure(let error):
                throw error
            case .snapshot(let job):
                let numbered = try frames[frameIndex].get()
                frameIndex += 1
                if job.player != nil, batch.scene != nil, !isMendReported {
                    // id mends and reports while building the first snapshot that looks at the world.
                    isMendReported = true
                    for _ in 0..<batch.mendedCount { printDeveloper("FIXING ENT->S.NUMBER!!!\n") }
                }
                clients[job.client].frames[Int(job.sequence) & (ClientFrame.count - 1)] = numbered.frame
                if job.isBot { continue }
                let encoded = messages[messageIndex]
                messageIndex += 1
                for note in encoded.notes { printDeveloper(note) }
                clients[job.client].reliableSent = job.reliableSequence
                var message = encoded.message
                if let failure = message.failure {
                    guard case .overflow = failure else { throw .drop("MSG_WriteDeltaEntity: \(failure)") }
                    print("WARNING: msg overflowed for \(job.name)\n")
                    message = MessageWriter()
                }
                sendMessage(message, to: job.client)
            }
        }
    }

    /// Gives each linked entity whose number doesn't match its place its right number, and returns how many there
    /// were (`SV_AddEntitiesVisibleFromPoint`, `sv_snapshot.c`).
    ///
    /// - Parameter game: The module's entities.
    /// - Returns: The count of entities mended.
    /// - Throws: `EngineError.drop` when the module doesn't have one of the entities it uses.
    func mendEntityNumbers<Game: GameState & ~Copyable>(in game: inout Game) throws(EngineError) -> Int {
        var count = 0
        for number in 0..<layout.entityCount {
            let entity: GameEntityHandle
            do { entity = try game.entityHandle(number, in: layout) } catch { throw .drop("\(error)") }
            guard game.number(.isLinked, at: entity) != 0, game.number(.number, at: entity) != Int32(number)
            else { continue }
            game.setNumber(.number, at: entity, to: Int32(number))
            count += 1
        }
        return count
    }
}
