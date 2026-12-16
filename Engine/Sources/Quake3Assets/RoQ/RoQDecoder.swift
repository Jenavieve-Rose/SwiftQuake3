// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/cl_cin.c` (the decoding half of `cin_cache`,
// `initRoQ`, `RoQ_init`, `RoQReset`, `CIN_PlayCinematic`).

/// What decoding a chunk asks of the client, in the order id's code does it.
///
/// ``RoQDecoder/interrupt(in:)`` returns them, so that the decoder stays a value with no clock or sound system:
/// the client carries them out at once, before it looks at the decoder again.
///
/// ```swift
/// for event in decoder.interrupt(in: &workspace) {
///     if case .samples(let samples) = event { play(samples) }
/// }
/// ```
public enum RoQEvent: Equatable, Sendable {
    /// The film's clock starts now: its start and last times become the client's scaled time (`RoQ_init` and a
    /// quad information chunk).
    case clockStarted

    /// The sound system runs, and its streamed samples start again from its present time, before a film's first
    /// stereo sound (`S_Update` then `s_rawend = s_soundtime`).
    case soundRestarted

    /// A sound chunk's samples, for the streamed sound (`S_RawSamples`).
    case samples(RoQSamples)
}

/// One film's decoding: where it is in its file, its frame size, and what it decoded last (the decoding half of
/// `cin_cache`, `cl_cin.c`).
///
/// The client keeps sixteen, one for each cinematic handle, for as long as it runs; like id's table they are never
/// cleared, so a handle used again keeps what its last film left in the fields a new film doesn't set. Each call
/// takes the ``RoQWorkspace`` all films share. ``open(_:in:)`` starts a film, ``interrupt(in:)`` reads one chunk
/// (`RoQInterrupt`), and ``restart(in:)`` goes back to the first (`RoQReset`). A frame is in the workspace's pixels
/// at ``frameOffset``, ``frameWidth`` by ``frameHeight``.
///
/// ```swift
/// var workspace = RoQWorkspace()
/// var decoder = RoQDecoder()
/// guard decoder.open(contents, in: &workspace) != nil else { return }
/// while decoder.status == .play {
///     let events = decoder.interrupt(in: &workspace)
///     if decoder.isDirty { show(decoder.frame(in: workspace)) }
/// }
/// ```
public struct RoQDecoder: Sendable {
    /// The film's file, read whole when it opened.
    public internal(set) var contents: [UInt8] = []

    /// The offset in ``contents`` of the next byte to read.
    var position = 0

    /// Where the film is in its playing (`status`).
    public var status = RoQStatus.idle

    /// A Boolean value that indicates whether the film starts again at its end (`looping`).
    public var isLooping = false

    /// A Boolean value that indicates whether the film stops at its end with its last frame shown (`holdAtEnd`).
    public var holdsAtEnd = false

    /// A Boolean value that indicates whether the film's sound is left out (`silent`).
    public var isSilent = false

    /// A Boolean value that indicates whether the frame changed since it was last drawn or uploaded (`dirty`).
    public var isDirty = false

    /// The file's size in bytes, which ends the film when ``played`` reaches it (`ROQSize`).
    public internal(set) var size = 0

    /// id's count of what was read: the next chunk's end as id reckons it (`RoQPlayed`).
    public internal(set) var played = 0

    /// The size of the data of the chunk read next, in bytes (`RoQFrameSize`).
    public internal(set) var chunkSize = 0

    /// The identifier of the chunk read next (`roq_id`).
    public internal(set) var chunkIdentifier = 0

    /// The argument of the chunk read next (`roq_flags`).
    public internal(set) var chunkArgument = 0

    /// The argument's high byte as a signed number, the horizontal mean of a frame's motion (`roqF0`).
    var motionX = 0

    /// The argument's low byte as a signed number, the vertical mean of a frame's motion (`roqF1`).
    var motionY = 0

    /// The frames a second the file's header gives, 30 when it gives none (`roqFPS`); id paces films at 30 anyway.
    public internal(set) var framesPerSecond = 0

    /// The frames drawn since the film started, or -1 before its quad information chunk (`numQuads`).
    public internal(set) var frameCount = 0

    /// The chunks of a packet still to read from the bytes already read (`inMemory`).
    var packetRemaining = 0

    /// The frame's size in pixels, as its quad information chunk gives it (`xsize`, `ysize`).
    public internal(set) var pictureSize = (width: 0, height: 0)

    /// The largest and smallest block sizes the quad information chunk gives, which id doesn't use (`maxsize`,
    /// `minsize`).
    public internal(set) var blockSizes = (largest: 0, smallest: 0)

    /// The width of the frames in pixels: 512 until the quad information chunk, then the film's (`CIN_WIDTH`).
    public internal(set) var frameWidth = 0

    /// The height of the frames in pixels (`CIN_HEIGHT`).
    public internal(set) var frameHeight = 0

    /// The bytes of a row of a frame (`samplesPerLine`).
    var lineBytes = 0

    /// The bytes of a frame, which is also where the second frame starts (`screenDelta`).
    var frameBytes = 0

    /// The byte offset from a frame to the other one: ``frameBytes`` for the first, minus that for the second
    /// (`t`).
    var otherFrameOffsets = (first: 0, second: 0)

    /// The offset in use for the frame being drawn (`normalBuffer0`).
    var otherFrameOffset = 0

    /// The number of cell places laid out (`onQuad`).
    var cellCount = 0

    /// The width and height id draws the frame at: the frame's own (`drawX`, `drawY`).
    ///
    /// id made them 256 for cards that couldn't hold wider textures; Metal always can.
    public internal(set) var drawSize = (width: 0, height: 0)

    /// The word offset in the workspace's pixels of the frame drawn last, or `nil` before the first (`buf`).
    ///
    /// Like id's pointer it outlives the film: a handle used again keeps its last film's until a new frame is drawn.
    public internal(set) var frameOffset: Int?

    /// Creates a decoder with nothing opened, as id's table starts.
    public init() {}

    /// Starts a film from its file: reads its header and its first chunk's, and plays it if it is a RoQ file
    /// (`initRoQ` and the end of `CIN_PlayCinematic`).
    ///
    /// The client has already reset the workspace, set its handle and the decoder's flags. The frame size goes back
    /// to 512 × 512 until the film's quad information chunk.
    ///
    /// ```swift
    /// workspace.reset()
    /// guard let events = decoder.open(contents, in: &workspace) else { return -1 }
    /// ```
    ///
    /// - Parameters:
    ///   - file: The film's whole file.
    ///   - workspace: The memory the films share.
    /// - Returns: The events of starting, or `nil` when the file doesn't start with id's identifier; the status is
    ///   then unchanged, and the client closes the film.
    public mutating func open(_ file: [UInt8], in workspace: inout RoQWorkspace) -> [RoQEvent]? {
        contents = file
        position = 0
        size = file.count
        frameWidth = 512
        frameHeight = 512
        workspace.setUpSquares()
        read(16, into: &workspace)
        guard workspace.short(0) == Int(RoQChunkKind.signature) else { return nil }
        let events = initialise(in: workspace)
        status = .play
        return events
    }

    /// Starts the film again from its first chunk (`RoQReset`), and marks it looped.
    ///
    /// ```swift
    /// let events = decoder.restart(in: &workspace)
    /// ```
    ///
    /// - Parameter workspace: The memory the films share.
    /// - Returns: The events of starting.
    public mutating func restart(in workspace: inout RoQWorkspace) -> [RoQEvent] {
        position = 0
        read(16, into: &workspace)
        let events = initialise(in: workspace)
        status = .looped
        return events
    }

    /// Forgets the film's file, as closing it does (`FS_FCloseFile`): a later ``restart(in:)`` reads nothing.
    ///
    /// ```swift
    /// decoder.close()
    /// ```
    public mutating func close() {
        contents = []
        position = 0
    }

    /// Reads the film's header and its first chunk's from the workspace (`RoQ_init`).
    ///
    /// - Parameter workspace: The memory the films share, with the first 16 bytes read.
    /// - Returns: The clock's start.
    private mutating func initialise(in workspace: RoQWorkspace) -> [RoQEvent] {
        played = 24
        framesPerSecond = workspace.short(6) == 0 ? 30 : workspace.short(6)
        frameCount = -1
        chunkIdentifier = workspace.short(8)
        chunkSize = workspace.short(10) | Int(workspace.byte(12)) << 16
        chunkArgument = workspace.short(14)
        return [.clockStarted]
    }

    /// Reads bytes of the file into the start of the workspace's chunk buffer (`Sys_StreamedRead`, `FS_Read`).
    ///
    /// Past the end of the file fewer bytes are read, and the buffer keeps what it held after them, as id's does.
    /// Reads longer than id's buffer and the 8 bytes after it, which only damaged films ask for, stop there.
    ///
    /// - Parameters:
    ///   - count: The number of bytes asked for.
    ///   - workspace: The memory the films share.
    mutating func read(_ count: Int, into workspace: inout RoQWorkspace) {
        let available = max(0, min(count, contents.count - position, workspace.file.count))
        for index in 0..<available { workspace.file[index] = contents[position + index] }
        position += max(0, min(count, contents.count - position))
    }

    /// Returns the frame drawn last, as bytes.
    ///
    /// ```swift
    /// let pixels = decoder.frame(in: workspace, width: 256, height: 256)
    /// ```
    ///
    /// - Parameters:
    ///   - workspace: The memory the films share.
    ///   - width: The pixels of a row to take; id takes ``drawSize``, or 256 to upload to a texture.
    ///   - height: The rows to take.
    /// - Returns: Four bytes a pixel, red first, rows from the top; `nil` before the first frame.
    public func frame(in workspace: RoQWorkspace, width: Int, height: Int) -> [UInt8]? {
        guard let frameOffset else { return nil }
        return workspace.pixelBytes(from: frameOffset, count: max(0, width * height))
    }
}
