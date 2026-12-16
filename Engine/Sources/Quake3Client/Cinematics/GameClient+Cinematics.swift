// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/cl_cin.c` (`CIN_PlayCinematic`, `CIN_StopCinematic`,
// `CIN_RunCinematic`, `CIN_SetExtents`, `CIN_SetLooping`, `CIN_CloseAllVideos`, `RoQShutdown`, `RoQReset`).
public import Quake3Assets
import Quake3Commands
import Quake3FileSystem
public import Quake3Foundation

extension GameClient {
    /// Starts a film and returns its handle (`CIN_PlayCinematic`).
    ///
    /// A name without a slash is looked for in `video/`. A film that isn't the console's reuses a slot already
    /// playing the same file. The file is read whole; a missing or empty one, or one that isn't a RoQ film, gives
    /// -1. A console film closes the menus, and makes the connection state ``ConnectionState/cinematic``.
    ///
    /// ```swift
    /// let handle = try client.playCinematic("idlogo.roq", area: SIMD4(0, 0, 640, 480), flags: .system)
    /// ```
    ///
    /// - Parameters:
    ///   - argument: The film's name, as given.
    ///   - area: Where it is drawn on the 640 × 480 screen: left, top, width and height.
    ///   - flags: How it plays.
    /// - Returns: The handle, 0 to 15, or -1 when the film can't play.
    /// - Throws: `EngineError.drop(_:)` when all sixteen slots are in use; `EngineError` when the menus fail.
    public func playCinematic(_ argument: String, area: SIMD4<Int32>, flags: CinematicFlags) throws(EngineError)
        -> Int32
    {
        let hasFolder = argument.contains("/") || argument.contains("\\")
        let name = String(gameBytes: (hasFolder ? argument : "video/" + argument).gameBytes.prefix(255))
        if !flags.contains(.system), let index = cinematics.slots.firstIndex(where: { $0.name == name }) {
            return Int32(index)
        }
        printDeveloper("SCR_PlayCinematic( \(argument) )\n")
        cinematics.workspace.reset()
        guard let handle = cinematics.slots.firstIndex(where: { $0.name.isEmpty }) else {
            throw .drop("CIN_HandleForVideo: none free")
        }
        cinematics.current = handle
        cinematics.workspace.currentHandle = handle
        cinematics.slots[handle].name = name
        guard let contents = (try? files.contents(of: name)) ?? nil, !contents.isEmpty else {
            printDeveloper("play(\(argument)), ROQSize<=0\n")
            cinematics.slots[handle].name = ""
            return -1
        }
        setCinematicExtents(Int32(handle), area: area)
        setCinematicLooping(Int32(handle), flags.contains(.loop))
        cinematics.slots[handle].film.holdsAtEnd = flags.contains(.hold)
        cinematics.slots[handle].altersGameState = flags.contains(.system)
        cinematics.slots[handle].wallState = 1
        cinematics.slots[handle].film.isSilent = flags.contains(.silent)
        cinematics.slots[handle].isShader = flags.contains(.shader)
        if flags.contains(.system) {
            _ = try callUserInterface(.setActiveMenu, UserInterfaceMenu.none.rawValue)
        } else {
            cinematics.slots[handle].wallState = variables.integer("r_inGameVideo")
        }
        guard let events = cinematics.decode(handle, { $0.open(contents, in: &$1) }) else {
            printDeveloper("trFMV::play(), invalid RoQ ID\n")
            try shutdownCinematic()
            return -1
        }
        apply(events, to: handle)
        printDeveloper("trFMV::play(), playing \(argument)\n")
        if flags.contains(.system) { state = .cinematic }
        closeConsole()
        sound.restartRawSamples()
        return Int32(handle)
    }

    /// Stops a film and closes it (`CIN_StopCinematic`).
    ///
    /// A film that has never drawn a frame isn't closed, and nor is the console's film while the connection state
    /// isn't ``ConnectionState/cinematic``.
    ///
    /// ```swift
    /// try client.stopCinematic(handle)
    /// ```
    ///
    /// - Parameter handle: The film.
    /// - Returns: The film's status: ``RoQStatus/endOfFile`` unless the console's film was left playing.
    /// - Throws: `EngineError` when the variable `nextmap` can't be cleared.
    @discardableResult
    public func stopCinematic(_ handle: Int32) throws(EngineError) -> RoQStatus {
        guard CinematicTable.isValid(handle), cinematics.slots[Int(handle)].film.status != .endOfFile else {
            return .endOfFile
        }
        let index = Int(handle)
        cinematics.current = index
        printDeveloper("trFMV::stop(), closing \(cinematics.slots[index].name)\n")
        guard cinematics.slots[index].film.frameOffset != nil else { return .endOfFile }
        if cinematics.slots[index].altersGameState, state != .cinematic { return cinematics.slots[index].film.status }
        cinematics.slots[index].film.status = .endOfFile
        try shutdownCinematic()
        return .endOfFile
    }

    /// Decodes the frames a film's clock has reached, and returns its status (`CIN_RunCinematic`).
    ///
    /// The clock is the scaled milliseconds of ``ClientEnvironment/milliseconds`` times `timescale`, and a film
    /// shows 30 frames a second of it. A film other than the last one run starts again from its first chunk, because
    /// the films share their frames' memory. A film that ends starts again if it loops, and is closed otherwise.
    ///
    /// ```swift
    /// if try client.runCinematic(handle) == .play { client.drawCinematic(handle) }
    /// ```
    ///
    /// - Parameter handle: The film.
    /// - Returns: Its status after the run.
    /// - Throws: `EngineError` when a console film's end can't clear the variable `nextmap`.
    @discardableResult
    public func runCinematic(_ handle: Int32) throws(EngineError) -> RoQStatus {
        guard CinematicTable.isValid(handle), cinematics.slots[Int(handle)].film.status != .endOfFile else {
            return .endOfFile
        }
        let index = Int(handle)
        if cinematics.workspace.currentHandle != index {
            cinematics.current = index
            cinematics.workspace.currentHandle = index
            cinematics.slots[index].film.status = .endOfFile
            resetCinematic()
        }
        if cinematics.slots[index].wallState < -1 { return cinematics.slots[index].film.status }
        cinematics.current = index
        if cinematics.slots[index].altersGameState, state != .cinematic { return cinematics.slots[index].film.status }
        if cinematics.slots[index].film.status == .idle { return .idle }
        let thisTime = UInt32(bitPattern: Int32(truncatingLikeX86: Double(cinematicClock())))
        let gap = Int32(bitPattern: thisTime &- cinematics.slots[index].lastTime)
        // C's abs of the smallest int is itself, which is less than 100.
        if cinematics.slots[index].isShader, gap != .min, abs(gap) > 100 {
            cinematics.slots[index].startTime &+= thisTime &- cinematics.slots[index].lastTime
        }
        cinematics.slots[index].framesDue = framesDue(index)
        var start = cinematics.slots[index].startTime
        while Int(cinematics.slots[index].framesDue) != cinematics.slots[index].film.frameCount,
            cinematics.slots[index].film.status == .play
        {
            interruptCinematic()
            if start != cinematics.slots[index].startTime {
                cinematics.slots[index].framesDue = framesDue(index)
                start = cinematics.slots[index].startTime
            }
        }
        cinematics.slots[index].lastTime = thisTime
        if cinematics.slots[index].film.status == .looped { cinematics.slots[index].film.status = .play }
        if cinematics.slots[index].film.status == .endOfFile {
            if cinematics.slots[index].film.isLooping { resetCinematic() } else { try shutdownCinematic() }
        }
        return cinematics.slots[index].film.status
    }

    /// Sets where a film is drawn, and marks its frame changed (`CIN_SetExtents`).
    ///
    /// Nothing changes for a film whose status is ``RoQStatus/endOfFile``, which includes a slot whose last film
    /// ended that way.
    ///
    /// - Parameters:
    ///   - handle: The film.
    ///   - area: Its left, top, width and height on the 640 × 480 screen.
    public func setCinematicExtents(_ handle: Int32, area: SIMD4<Int32>) {
        guard CinematicTable.isValid(handle), cinematics.slots[Int(handle)].film.status != .endOfFile else { return }
        cinematics.slots[Int(handle)].area = area
        cinematics.slots[Int(handle)].film.isDirty = true
    }

    /// Sets whether a film starts again at its end, unless its status is ``RoQStatus/endOfFile`` (`CIN_SetLooping`).
    ///
    /// - Parameters:
    ///   - handle: The film.
    ///   - isLooping: Whether it loops.
    func setCinematicLooping(_ handle: Int32, _ isLooping: Bool) {
        guard CinematicTable.isValid(handle), cinematics.slots[Int(handle)].film.status != .endOfFile else { return }
        cinematics.slots[Int(handle)].film.isLooping = isLooping
    }

    /// Stops every film that has a file (`CIN_CloseAllVideos`), as clearing the hunk does.
    ///
    /// ```swift
    /// try client.closeAllCinematics()
    /// ```
    ///
    /// - Throws: `EngineError` when a console film's end can't clear the variable `nextmap`.
    public func closeAllCinematics() throws(EngineError) {
        for handle in 0..<CinematicTable.handleCount where !cinematics.slots[handle].name.isEmpty {
            try stopCinematic(Int32(handle))
        }
    }

    /// Closes the current film, if it has drawn and isn't idle (`RoQShutdown`).
    ///
    /// The end of the console's film disconnects, and queues the variable `nextmap`'s text, which it clears.
    ///
    /// - Throws: `EngineError` when `nextmap` can't be cleared.
    func shutdownCinematic() throws(EngineError) {
        let index = cinematics.current
        guard index >= 0, cinematics.slots[index].film.frameOffset != nil,
            cinematics.slots[index].film.status != .idle
        else { return }
        printDeveloper("finished cinematic\n")
        cinematics.slots[index].film.status = .idle
        cinematics.slots[index].film.close()
        if cinematics.slots[index].altersGameState {
            state = .disconnected
            // Not `vstr nextmap`: a `devmap` that cut the intro short would have set it by then (`cl_cin.c`).
            let next = variables.string("nextmap")
            if !next.isEmpty {
                shell.addCommandText(next + "\n")
                try setVariable("nextmap", to: "")
            }
            cinematics.screen = -1
        }
        cinematics.slots[index].name = ""
        cinematics.current = -1
    }

    /// Starts the current film again from its first chunk (`RoQReset`).
    func resetCinematic() {
        let index = cinematics.current
        guard index >= 0 else { return }
        apply(cinematics.decode(index) { $0.restart(in: &$1) }, to: index)
    }

    /// Reads and decodes the current film's next chunk (`RoQInterrupt`).
    func interruptCinematic() {
        let index = cinematics.current
        guard index >= 0 else { return }
        apply(cinematics.decode(index) { $0.interrupt(in: &$1) }, to: index)
    }

    /// Carries out what decoding asked for: the film's clock starting, and its sound.
    ///
    /// - Parameters:
    ///   - events: The decoder's events, in order.
    ///   - index: The film's handle.
    private func apply(_ events: [RoQEvent], to index: Int) {
        for event in events {
            switch event {
            case .clockStarted:
                let now = UInt32(truncatingIfNeeded: Int64(exactly: cinematicClock().rounded(.towardZero)) ?? 0)
                cinematics.slots[index].startTime = now
                cinematics.slots[index].lastTime = now
            case .soundRestarted:
                sound.update()
                sound.restartRawSamples()
            case .samples(let samples):
                sound.playRawSamples(
                    count: samples.count, rate: RoQSamples.rate, width: 2, channels: samples.channels,
                    data: samples.data, volume: 1)
            }
        }
    }

    /// Returns the films' clock: the scaled milliseconds times `timescale` (`CL_ScaledMilliseconds()` times
    /// `com_timescale->value`).
    ///
    /// - Returns: The time, in milliseconds scaled twice by `timescale`.
    private func cinematicClock() -> Float {
        let timescale = variables.number("timescale")
        let scaled = Int32(truncatingLikeX86: Double(Float(environment.milliseconds()) * timescale))
        return Float(scaled) * timescale
    }

    /// Returns the frames a film should have drawn by now: 30 a second since its start (`tfps`).
    ///
    /// - Parameter index: The film's handle.
    /// - Returns: The frame count.
    private func framesDue(_ index: Int) -> Int32 {
        Int32(truncatingLikeX86: Double((cinematicClock() - Float(cinematics.slots[index].startTime)) * 3 / 100))
    }
}
