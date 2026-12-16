// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3VM

extension GameClient {
    /// Answers the cgame's calls of the sound system, through ``SoundSystem`` (`CL_CgameSystemCalls`,
    /// `cl_cgame.c`).
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - arguments: Its arguments.
    ///   - memory: The cgame's memory.
    /// - Returns: The call's answer: a sound's handle for `trap_S_RegisterSound`, otherwise 0.
    /// - Throws: `EngineError` when the sound system stops the game; `VMError.Reason` for an address outside the
    ///   memory.
    func performSoundCall(
        _ call: ClientGameImport, _ arguments: SystemCallArguments, in memory: inout VMMemory
    ) throws -> Int32 {
        switch call {
        case .startSound:
            let origin = try arguments.optionalAddress(0, in: memory).map { address throws(VMError.Reason) in
                try memory.vector(at: address)
            }
            sound.startSound(
                arguments.integer(3, in: memory), at: origin, entity: arguments.integer(1, in: memory),
                channel: arguments.integer(2, in: memory))
        case .startLocalSound:
            sound.startLocalSound(arguments.integer(0, in: memory), channel: arguments.integer(1, in: memory))
        case .clearLoopingSounds: sound.clearLoopingSounds(killingAll: arguments.integer(0, in: memory) != 0)
        case .addLoopingSound, .addRealLoopingSound:
            sound.addLoopingSound(
                arguments.integer(3, in: memory), entity: arguments.integer(0, in: memory),
                origin: try memory.vector(at: try arguments.address(1, in: memory)),
                velocity: try memory.vector(at: try arguments.address(2, in: memory)),
                isReal: call == .addRealLoopingSound)
        case .stopLoopingSound: sound.stopLoopingSound(entity: arguments.integer(0, in: memory))
        case .updateEntityPosition:
            sound.updateEntityPosition(
                entity: arguments.integer(0, in: memory),
                origin: try memory.vector(at: try arguments.address(1, in: memory)))
        case .respatialize:
            var words = MemoryWords(try memory.readBytes(at: try arguments.address(2, in: memory), count: 36))
            sound.respatialize(
                entity: arguments.integer(0, in: memory),
                origin: try memory.vector(at: try arguments.address(1, in: memory)), axis: words.axis(),
                isUnderwater: arguments.integer(3, in: memory) != 0)
        case .registerSound:
            let handle = try sound.register(
                try arguments.string(0, in: memory), isCompressed: arguments.integer(1, in: memory) != 0)
            print(sound.takeOutput())
            return handle
        case .startBackgroundTrack:
            sound.startBackgroundTrack(
                introduction: try arguments.string(0, in: memory), loop: try arguments.string(1, in: memory))
        case .stopBackgroundTrack: sound.stopBackgroundTrack()
        default: break
        }
        if let error = sound.takeError() { throw error }
        return 0
    }
}
