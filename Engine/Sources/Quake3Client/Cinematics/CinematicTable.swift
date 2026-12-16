// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/cl_cin.c` (`cin_cache`, `cinTable`, `currentHandle`,
// `CL_handle`) and `code/game/q_shared.h` (`CIN_system` and the other flags).
public import Quake3Assets

/// How a film plays, as the modules and the console ask for it (`CIN_system`, `CIN_loop` and the others,
/// `q_shared.h`).
///
/// ```swift
/// let handle = try client.playCinematic("tier1.roq", area: SIMD4(0, 0, 640, 480), flags: [.loop, .silent])
/// ```
public struct CinematicFlags: OptionSet, Sendable {
    /// The bits, as the modules pass them.
    public let rawValue: Int32

    /// Creates flags from the modules' bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// A full-screen film the client plays by itself: the connection state becomes ``ConnectionState/cinematic``,
    /// and the end runs `nextmap` (`CIN_system`).
    public static let system = CinematicFlags(rawValue: 1)

    /// The film starts again at its end (`CIN_loop`).
    public static let loop = CinematicFlags(rawValue: 2)

    /// The film stops at its end with its last frame shown (`CIN_hold`).
    public static let hold = CinematicFlags(rawValue: 4)

    /// The film's sound is left out (`CIN_silent`).
    public static let silent = CinematicFlags(rawValue: 8)

    /// The film plays on a surface, for a material's video stage, and its clock skips time it wasn't drawn
    /// (`CIN_shader`).
    public static let shader = CinematicFlags(rawValue: 16)
}

/// One of the client's sixteen films (`cin_cache`, `cl_cin.c`): its file's name, its decoding, where it is drawn
/// and its clock.
///
/// A slot is free when its name is empty. Like id's, a slot is never cleared: a film that reuses it keeps what the
/// last one left in what it doesn't set, which includes the status that decides whether its extents and looping can
/// be set.
struct CinematicSlot {
    /// The film's path, empty when the slot is free (`fileName`).
    var name = ""

    /// The film's decoding: its file, status, flags and frame (the decoding half of `cin_cache`).
    var film = RoQDecoder()

    /// Where the film is drawn on the 640 × 480 screen: left, top, width and height (`xpos`, `ypos`, `width`,
    /// `height`).
    var area: SIMD4<Int32> = .zero

    /// A Boolean value that indicates whether the film is the console's full-screen one (`alterGameState`).
    var altersGameState = false

    /// A Boolean value that indicates whether the film plays on a surface (`shader`).
    var isShader = false

    /// The film clock's time at the film's first frame, in scaled milliseconds (`startTime`).
    var startTime: UInt32 = 0

    /// The film clock's time when the film last ran (`lastTime`).
    var lastTime: UInt32 = 0

    /// The frames that should have been drawn by now (`tfps`).
    var framesDue: Int32 = 0

    /// Whether the film's frames go to a surface: 1 while they do, 0 or less while they don't, and -2 or less
    /// when they no longer run (`playonwalls`).
    var wallState: Int32 = 0
}

/// The client's sixteen films and what they share (`cinTable`, `cin`, `currentHandle` and `CL_handle`,
/// `cl_cin.c`).
///
/// ``GameClient`` keeps one for as long as it runs. Its functions in `GameClient+Cinematics.swift` follow id's
/// `CIN_` functions, and those in `GameClient+ScreenCinematic.swift` the console's full-screen film.
///
/// ```swift
/// var table = CinematicTable()
/// table.slots[0].film.isLooping = true
/// ```
struct CinematicTable {
    /// The number of films that can play at once (`MAX_VIDEO_HANDLES`).
    static let handleCount = 16

    /// The films, by handle.
    var slots = [CinematicSlot](repeating: CinematicSlot(), count: handleCount)

    /// The memory every film decodes in (`cin`).
    var workspace = RoQWorkspace()

    /// The handle the functions are working on, or -1 for none (`currentHandle`).
    var current = -1

    /// The console's full-screen film, or -1 for none (`CL_handle`).
    var screen = -1

    /// Returns `true` if `handle` names a slot; otherwise, `false`.
    ///
    /// - Parameter handle: A handle from a module or the console.
    /// - Returns: Whether it is 0 to 15.
    static func isValid(_ handle: Int32) -> Bool {
        handle >= 0 && handle < Int32(handleCount)
    }

    /// Runs `body` on a slot's film and the shared workspace, and returns its result.
    ///
    /// The film is taken out of its slot while `body` runs, so that the film and the workspace, both parts of the
    /// table, can be changed at once without copying either.
    ///
    /// ```swift
    /// let events = cinematics.decode(handle) { film, workspace in film.interrupt(in: &workspace) }
    /// ```
    ///
    /// - Parameters:
    ///   - index: The film's handle, 0 to 15.
    ///   - body: Called once with the film and the workspace; returns what the call returns.
    /// - Returns: What `body` returned.
    mutating func decode<Result>(
        _ index: Int, _ body: (inout RoQDecoder, inout RoQWorkspace) -> Result
    ) -> Result {
        var film = slots[index].film
        slots[index].film = RoQDecoder()
        defer { slots[index].film = film }
        return body(&film, &workspace)
    }
}

/// What a film's run gives a surface's video stage: its frame, as `CIN_UploadCinematic` hands it to the renderer.
///
/// The renderer's video stages take this through the host, which turns it into the renderer's own frame type.
///
/// ```swift
/// if let picture = try client.runShaderCinematic(handle) { upload(picture.pixels) }
/// ```
public struct CinematicPicture: Equatable, Sendable {
    /// The width of the texture in texels: always 256, as id uploads.
    public var columns: Int

    /// The height of the texture in texels: always 256.
    public var rows: Int

    /// The texels: red, green, blue and an alpha of 255, rows top first, `columns * rows * 4` bytes.
    ///
    /// They are the first 256 × 256 pixels of the film's frame memory, whatever the film's size, as id's are.
    public var pixels: [UInt8]

    /// The film's handle, which picks its texture.
    public var client: Int

    /// A Boolean value that indicates whether the texels changed since the last upload.
    public var isDirty: Bool
}
