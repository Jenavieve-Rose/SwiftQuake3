// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/snd_dma.c` and `snd_mem.c`: registration, the
// console output and the map's walls of the client's sound system.
import Quake3Assets
import Quake3Client
import Quake3Commands
public import Quake3Foundation

extension DirectedSoundSystem {
    /// Unmutes, and registers the hit sound first after a restart (`S_BeginRegistration`).
    public func beginRegistration() {
        director.beginRegistration()
        do { try registry.beginRegistration() } catch { self.error = error }
        loadPendingSounds()
    }

    /// Registers a sound by name and returns its handle (`S_RegisterSound`).
    ///
    /// - Parameters:
    ///   - name: The sound's path.
    ///   - isCompressed: Whether id would have compressed it, which only saved memory and is ignored.
    /// - Returns: The handle, or 0 for a missing sound.
    /// - Throws: `EngineError.fatal` for an empty name or a full registry.
    public func register(_ name: String, isCompressed: Bool) throws(EngineError) -> Int32 {
        let handle = try registry.register(name)
        loadPendingSounds()
        return handle.rawValue
    }

    /// Gives the output the sounds the registry has decoded since the last time.
    ///
    /// It runs at registration, outside any frame, as id read each sound's file in `S_RegisterSound`. Without an
    /// output the sounds wait for the next start, which loads every registered sound.
    func loadPendingSounds() {
        let pending = registry.takePendingSounds()
        guard let output, !pending.isEmpty else { return }
        output.load(pending.map(newSound))
    }

    /// Returns a registered sound with its samples, for the output to load.
    ///
    /// - Parameter handle: The sound's number.
    /// - Returns: The sound and its samples.
    func newSound(_ handle: SoundHandle) -> AudioFrame.NewSound {
        AudioFrame.NewSound(handle: handle, sample: registry[handle].sample)
    }

    /// Returns what the registry and the director printed since the last time, and forgets it.
    ///
    /// Messages for developers are left out unless ``showsDeveloperMessages`` is on.
    ///
    /// - Returns: The text.
    public func takeOutput() -> String {
        defer { failures = [] }
        return (failures + registry.takeNotices() + director.takeNotices() + music.takeNotices() + raw.takeNotices())
            .filter { notice in showsDeveloperMessages || !notice.isForDevelopers }
            .map(\.text).joined()
    }

    /// Reads a map's solid brushes into walls for the output, replacing the last map's (design doc 12.7).
    ///
    /// The walls are made here, while the map loads, and reach the output with the next frame. A map that can't
    /// be read leaves no walls, since the collision code that read it first has already reported why.
    ///
    /// - Parameter path: The map's path.
    public func loadWorld(_ path: String) {
        guard let bytes = try? read(path), let file = try? BSPFile(contents: bytes, file: path) else {
            return unloadWorld()
        }
        let geometry = OccluderGeometry(file: file)
        loaded = geometry
        worldChange = .load(geometry)
    }

    /// Removes the map's walls with the next frame.
    public func unloadWorld() {
        loaded = nil
        worldChange = .unload
    }

    /// Returns the error a call stopped with since the last time, and forgets it.
    ///
    /// - Returns: The error, or `nil`.
    public func takeError() -> EngineError? {
        defer { error = nil }
        return error
    }
}
