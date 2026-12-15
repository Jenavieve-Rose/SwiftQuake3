// SPDX-License-Identifier: GPL-2.0-or-later

/// A picture stretched over a rectangle of the screen (`stretchPicCommand_t`, `tr_local.h`).
///
/// ```swift
/// let picture = StretchPicture(
///     material: handle, rectangle: [0, 0, 640, 480], textureCoordinates: [0, 0, 1, 1])
/// ```
public struct StretchPicture: Equatable, Sendable {
    /// The material drawn, already resolved from the caller's handle (`R_GetShaderByHandle`).
    public var material: MaterialHandle

    /// The rectangle: its left, top, width and height, in pixels from the screen's top left.
    public var rectangle: SIMD4<Float>

    /// The part of the image: *s* and *t* of its top left, then of its bottom right.
    public var textureCoordinates: SIMD4<Float>

    /// Creates a picture.
    ///
    /// - Parameters:
    ///   - material: The material.
    ///   - rectangle: The left, top, width and height in pixels.
    ///   - textureCoordinates: *s* and *t* of the top left, then of the bottom right.
    public init(material: MaterialHandle, rectangle: SIMD4<Float>, textureCoordinates: SIMD4<Float>) {
        self.material = material
        self.rectangle = rectangle
        self.textureCoordinates = textureCoordinates
    }
}

/// A frame of a film, as the client's cinematic code hands it over (`RE_StretchRaw`, `RE_UploadCinematic`).
///
/// ```swift
/// let frame = CinematicFrame(columns: 256, rows: 256, pixels: pixels, client: 0, isDirty: true)
/// ```
public struct CinematicFrame: Equatable, Sendable {
    /// The frame's width in texels.
    public var columns: Int

    /// The frame's height in texels.
    public var rows: Int

    /// The texels: red, green, blue and an unused byte each, rows top first, `columns * rows * 4` bytes.
    public var pixels: [UInt8]

    /// The film's number, which picks its `*scratch` texture (0 to 31).
    public var client: Int

    /// A Boolean value that indicates whether the pixels changed since the film's last frame.
    public var isDirty: Bool

    /// Creates a frame.
    ///
    /// - Parameters:
    ///   - columns: The width in texels.
    ///   - rows: The height in texels.
    ///   - pixels: The texels, four bytes each, rows top first.
    ///   - client: The film's number.
    ///   - isDirty: Whether the pixels changed since the last frame.
    public init(columns: Int, rows: Int, pixels: [UInt8], client: Int, isDirty: Bool) {
        self.columns = columns
        self.rows = rows
        self.pixels = pixels
        self.client = client
        self.isDirty = isDirty
    }
}

/// One command from the front end to the back end (`renderCommand_t`, `tr_local.h`).
///
/// The two cinematic commands were not in id's list: `RE_StretchRaw` ran every queued command first
/// (`R_SyncRenderThread`) and then drew at once, and `RE_UploadCinematic` was called by the back end itself while
/// it drew. Running them in their place in the list keeps the same order, so they take no room in it.
public enum RenderCommand: Equatable, Sendable {
    /// Sets the colour of the pictures after it: red, green, blue and alpha, 0 to 1 (`RC_SET_COLOR`).
    case setColour(SIMD4<Float>)

    /// Draws a picture (`RC_STRETCH_PIC`).
    case stretchPicture(StretchPicture)

    /// Starts the frame's drawing (`RC_DRAW_BUFFER`).
    case drawBuffer

    /// Ends the frame and shows it (`RC_SWAP_BUFFERS`).
    case swapBuffers

    /// Draws a film's frame over a rectangle given as left, top, width and height in pixels (`RE_StretchRaw`).
    case stretchRaw(rectangle: SIMD4<Int32>, frame: CinematicFrame)

    /// Puts a film's frame in its texture without drawing it (`RE_UploadCinematic`).
    case uploadCinematic(CinematicFrame)

    /// Reads the frame back for a screenshot where the command falls (`RC_SCREENSHOT`, `R_TakeScreenshot`).
    case screenshot(ScreenshotRequest)

    /// Draws a 3D view: its sorted draw surfaces, which the planner reads from the front end's list
    /// (`RC_DRAW_SURFS`, `R_AddDrawSurfCmd`).
    case drawSurfaces(RenderedView)

    /// The size id's 32-bit build gave the command in its list, in bytes.
    var size: Int {
        switch self {
        case .setColour: 20
        case .stretchPicture: 40
        case .drawBuffer: 8
        case .swapBuffers: 4
        case .screenshot: 28
        // The id, the refdef (408 bytes), the view's parameters (492), and the surfaces' pointer and count.
        case .drawSurfaces: 912
        case .stretchRaw, .uploadCinematic: 0
        }
    }
}

/// The commands the front end records for the back end in one frame (`renderCommandList_t`, `tr_cmds.c`).
///
/// id gave the list a fixed budget of bytes and dropped any command that didn't fit, always keeping room for the
/// end of the list; the port counts each command at the size id's 32-bit build gave it, so the same commands are
/// dropped. The back end takes the whole list at the end of the frame.
///
/// ```swift
/// var list = RenderCommandList()
/// list.add(.setColour([1, 1, 1, 1]))
/// let commands = list.takeCommands()
/// ```
public struct RenderCommandList: Sendable {
    /// The list's budget in bytes (`MAX_RENDER_COMMANDS`).
    public static let capacity = 0x40000

    /// The bytes always kept for the end of the list (`RC_END_OF_LIST`).
    static let endSize = 4

    /// The commands so far, in order.
    public private(set) var commands: [RenderCommand] = []

    /// The bytes the commands take (`used`).
    public private(set) var used = 0

    /// Creates an empty list.
    public init() {}

    /// Adds a command, or drops it when the list is full (`R_GetCommandBuffer`).
    ///
    /// - Parameter command: The command.
    /// - Returns: `true` if the command was added; otherwise, `false`.
    @discardableResult
    public mutating func add(_ command: RenderCommand) -> Bool {
        guard command.size == 0 || used + command.size + Self.endSize <= Self.capacity else { return false }
        used += command.size
        commands.append(command)
        return true
    }

    /// Returns the commands and empties the list, as `R_IssueRenderCommands` does when it hands them over.
    ///
    /// - Returns: The commands, in order.
    public mutating func takeCommands() -> [RenderCommand] {
        defer {
            commands = []
            used = 0
        }
        return commands
    }
}
