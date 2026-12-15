// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3FileSystem
public import Quake3Foundation

/// A sound system that plays nothing and writes every call down, for tests and headless clients (design doc 8.7).
///
/// Its registry follows id's (`snd_dma.c`), which the comparison harness's recording sound system
/// (`Reference/id/client_sound.c`) also follows: sounds keep their handles for the system's whole life, names are
/// compared case aside, and the first registration into an empty registry is `sound/feedback/hit.wav`, handle 0. A
/// sound whose file can't be read, or whose name starts with `*`, keeps its handle and answers 0 with id's warning.
///
/// ```swift
/// let sound = RecordingSoundSystem(files: files, recording: recording)
/// sound.beginRegistration()
/// let handle = try sound.register("sound/misc/menu1.wav", isCompressed: false)  // 1
/// ```
public final class RecordingSoundSystem: SoundSystem {
    /// The game's files, which tell whether a sound is there.
    private let files: GameFileSystem

    /// Where the calls are written.
    private let recording: CallRecording

    /// The registered sounds' names and whether each was found, in handle order from 0.
    private var sounds: [(name: String, isFound: Bool)] = []

    /// What the system printed since it was last taken.
    private var output = ""

    /// Creates a sound system with nothing registered.
    ///
    /// - Parameters:
    ///   - files: The game's files.
    ///   - recording: Where the calls are written.
    public init(files: GameFileSystem, recording: CallRecording) {
        self.files = files
        self.recording = recording
    }

    /// Writes a sound call.
    ///
    /// - Parameter text: The call after `sound` and a tab.
    private func record(_ text: String) { recording.record("sound\t" + text) }

    /// Records the sound system's start (`init`).
    public func start() { record("init") }

    /// Records the sound system's shutdown (`shutdown`).
    public func shutdown() { record("shutdown") }

    /// Records a sound started (`start`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - origin: Where it plays, or `nil` to follow the entity.
    ///   - entity: The entity it belongs to.
    ///   - channel: Its channel.
    public func startSound(_ sound: Int32, at origin: Vector3?, entity: Int32, channel: Int32) {
        record("start" + (origin?.recordedFields ?? "\tnone") + "\t\(entity)\t\(channel)\t\(sound)")
    }

    /// Records a sound played without a place (`startlocal`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - channel: Its channel.
    public func startLocalSound(_ sound: Int32, channel: Int32) { record("startlocal\t\(sound)\t\(channel)") }

    /// Records the music started (`startbackground`).
    ///
    /// - Parameters:
    ///   - introduction: The track played first.
    ///   - loop: The track looped after it.
    public func startBackgroundTrack(introduction: String, loop: String) {
        record("startbackground\t\(introduction)\t\(loop)")
    }

    /// Records the music stopped (`stopbackground`).
    public func stopBackgroundTrack() { record("stopbackground") }

    /// Records raw samples queued, with a checksum of their bytes (`rawsamples`).
    ///
    /// - Parameters:
    ///   - count: The number of samples.
    ///   - rate: Their rate in hertz.
    ///   - width: The bytes of a sample.
    ///   - channels: The channels.
    ///   - data: The samples' bytes.
    ///   - volume: The volume, from 0 to 1.
    public func playRawSamples(count: Int32, rate: Int32, width: Int32, channels: Int32, data: [UInt8], volume: Float) {
        record("rawsamples\t\(count)\t\(rate)\t\(width)\t\(channels)\t" + data.recordedChecksum + volume.recordedField)
    }

    /// Records every sound stopped (`stopall`).
    public func stopAllSounds() { record("stopall") }

    /// Records the looping sounds cleared for the frame (`clearloops`).
    ///
    /// - Parameter isKillingAll: Whether real looping sounds stop too.
    public func clearLoopingSounds(killingAll isKillingAll: Bool) { record("clearloops\t\(isKillingAll ? 1 : 0)") }

    /// Records a looping sound for this frame (`addloop` or `addrealloop`).
    ///
    /// - Parameters:
    ///   - sound: The sound's handle.
    ///   - entity: The entity it belongs to.
    ///   - origin: Where it plays.
    ///   - velocity: How fast it moves, for Doppler.
    ///   - isReal: Whether it keeps playing until stopped rather than for one frame.
    public func addLoopingSound(_ sound: Int32, entity: Int32, origin: Vector3, velocity: Vector3, isReal: Bool) {
        record(
            (isReal ? "addrealloop" : "addloop") + "\t\(entity)" + origin.recordedFields + velocity.recordedFields
                + "\t\(sound)")
    }

    /// Records an entity's looping sound stopped (`stoploop`).
    ///
    /// - Parameter entity: The entity.
    public func stopLoopingSound(entity: Int32) { record("stoploop\t\(entity)") }

    /// Records where the listener is and which way it faces (`respatialize`).
    ///
    /// - Parameters:
    ///   - entity: The listener's entity.
    ///   - origin: The listener's position.
    ///   - axis: The listener's forward, left and up.
    ///   - isUnderwater: Whether the listener is in a liquid.
    public func respatialize(entity: Int32, origin: Vector3, axis: Axis, isUnderwater: Bool) {
        record(
            "respatialize\t\(entity)" + origin.recordedFields + axis.forward.recordedFields + axis.left.recordedFields
                + axis.up.recordedFields + "\t\(isUnderwater ? 1 : 0)")
    }

    /// Records an entity's position for its sounds (`entityposition`).
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - origin: Its position.
    public func updateEntityPosition(entity: Int32, origin: Vector3) {
        record("entityposition\t\(entity)" + origin.recordedFields)
    }

    /// Records the sound system's frame (`update`).
    public func update() { record("update") }

    /// Records the sound system being turned off (`disable`).
    public func disable() { record("disable") }

    /// Records the mixing buffer cleared (`clearbuffer`).
    public func clearBuffer() { record("clearbuffer") }

    /// Records the start of registration and registers the hit sound first, as `S_BeginRegistration` does
    /// (`beginregistration`).
    public func beginRegistration() {
        record("beginregistration")
        if sounds.isEmpty { sounds.append(("sound/feedback/hit.wav", isThere("sound/feedback/hit.wav"))) }
    }

    /// Records a sound's registration and returns its handle, the same for the same name (`register`).
    ///
    /// A missing file prints the same warning as `S_RegisterSound` and returns 0.
    ///
    /// - Parameters:
    ///   - name: The sound's path.
    ///   - isCompressed: Whether the sound may be kept compressed.
    /// - Returns: The handle, or 0 for a missing sound or a name of `MAX_QPATH` bytes or more.
    /// - Throws: `EngineError.fatal(_:)` for an empty name.
    public func register(_ name: String, isCompressed: Bool) throws(EngineError) -> Int32 {
        record("register\t\(name)\t\(isCompressed ? 1 : 0)")
        guard name.gameBytes.count < GamePath.maximumLength else {
            output += "Sound name exceeds MAX_QPATH\n"
            return 0
        }
        let index: Int
        if let found = sounds.firstIndex(where: { $0.name.matchesIgnoringCase(name) }) {
            index = found
        } else {
            guard !name.isEmpty else { throw .fatal("S_FindName: empty name\n") }
            sounds.append((name, !name.hasPrefix("*") && isThere(name)))
            index = sounds.count - 1
        }
        guard sounds[index].isFound else {
            output += "^3WARNING: could not find \(sounds[index].name) - using default\n"
            return 0
        }
        return Int32(index)
    }

    /// Returns the console text the calls printed since the last call, and forgets it.
    ///
    /// - Returns: The text.
    public func takeOutput() -> String {
        defer { output = "" }
        return output
    }

    /// Returns `true` if a sound's file can be read and isn't empty; otherwise, `false`.
    ///
    /// - Parameter name: The sound's path.
    /// - Returns: Whether it is there.
    private func isThere(_ name: String) -> Bool {
        guard let contents = try? files.contents(of: name) else { return false }
        return !contents.isEmpty
    }
}
