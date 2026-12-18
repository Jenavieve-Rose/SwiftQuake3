// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3BotLibrary
public import Quake3Commands
public import Quake3FileSystem
import Quake3Foundation
public import Quake3Networking
public import Quake3VM

/// The game's client: its connection, the level it shows, the cgame and user interface it runs, its console and its
/// input (`cls`, `cl` and `clc`, `client.h`; `cl_main.c`).
///
/// The host makes one at start-up, gives it the renderer and the sound system through ``SceneRenderer`` and
/// ``SoundSystem``, and calls ``runFrame(milliseconds:)`` once a frame. Commands reach it through the command
/// buffer it owns, which is the console's: the client is the ``CommandContext`` its commands run on. Packets from
/// the server come in through ``receive(_:from:)``; the packets it sends are queued for the host
/// (``takeOutgoingPackets()``).
///
/// The cgame and the user interface are bytecode modules (``clientGame`` and ``userInterface``), whose system calls
/// the bridges answer with this client's state. A module is taken out of its property while it runs, so that a
/// system call can't reach it again.
///
/// ```swift
/// let client = GameClient(files: files, renderer: renderer, sound: sound)
/// try client.start()
/// client.addCommandText("demo four.dm_68\n")
/// try client.executeCommandBuffer()
/// try client.runFrame(milliseconds: 50)
/// ```
public final class GameClient: KeyCommandContext, VMCommandContext, FileCommandContext {
    /// The game's files.
    public let files: GameFileSystem

    /// What draws.
    public let renderer: any SceneRenderer

    /// What plays sounds.
    public let sound: any SoundSystem

    /// The clocks and the platform's other answers.
    public let environment: ClientEnvironment

    /// The modules translated to Swift before the engine was built.
    let translations: [any TranslatedModule.Type]

    /// The console's command buffer.
    public var commandBuffer = CommandBuffer()

    /// The console's commands.
    public var commands = CommandRegistry<GameClient>()

    /// The console variables.
    public var variables: ConsoleVariables

    /// The commands bound to keys.
    public var bindings = KeyBindings()

    /// How far the client is with a server or a demo.
    public internal(set) var state = ConnectionState.uninitialized

    /// The client's clock: the sum of the frames' milliseconds (`cls.realtime`).
    public internal(set) var realTime: Int32 = 0

    /// The milliseconds of this frame (`cls.frametime`).
    public internal(set) var frameTime: Int32 = 0

    /// The milliseconds of this frame before `cl_avidemo` (`cls.realFrametime`).
    public internal(set) var realFrameTime: Int32 = 0

    /// The number of frames run.
    public internal(set) var frameCount = 0

    /// Who gets the keys: the console, the user interface, chat or the cgame.
    public internal(set) var keyCatchers: KeyCatchers = []

    /// Which keys are down.
    public internal(set) var keys = KeyStates()

    /// A Boolean value that indicates whether typing replaces characters rather than inserting them.
    public internal(set) var isOverstriking = false

    /// What the renderer said it can do, which the modules read.
    public internal(set) var configuration = RendererConfiguration()

    /// The shader of the console's characters, `gfx/2d/bigchars`.
    var characterShader: Int32 = 0

    /// The plain white shader.
    var whiteShader: Int32 = 0

    /// The console's background shader.
    var consoleShader: Int32 = 0

    /// A Boolean value that indicates whether the renderer has started.
    var isRendererStarted = false

    /// A Boolean value that indicates whether the sound system has started.
    var isSoundStarted = false

    /// A Boolean value that indicates whether the sound system takes registrations.
    var isSoundRegistered = false

    /// A Boolean value that indicates whether the user interface has started.
    var isUserInterfaceStarted = false

    /// A Boolean value that indicates whether the cgame has started.
    var isClientGameStarted = false

    /// A Boolean value that indicates whether the screen may be drawn.
    var isScreenReady = false

    /// How deep ``updateScreen()`` is in itself.
    var screenDepth = 0

    /// The server's name as typed, or the demo's.
    public internal(set) var serverName = ""

    /// The update server's answer, which the user interface shows.
    var updateInformation = ""

    /// The level.
    public internal(set) var level = ClientLevel()

    /// The connection.
    public internal(set) var connection = ClientConnection()

    /// The console's text.
    public internal(set) var console = GameConsole()

    /// The line typed on the console.
    public internal(set) var consoleField = EditField(visibleWidth: GameConsole.lineWidth)

    /// Reads the system clipboard's text, which a paste into the console or the chat line types
    /// (`Sys_GetClipboardData`).
    ///
    /// The app gives one that reads the general pasteboard; the default has nothing to paste. Only the text before
    /// the first line break or backspace is typed, as in id's ports.
    ///
    /// ```swift
    /// client.readClipboard = { "connect localhost" }
    /// ```
    public var readClipboard: @Sendable () -> String = { "" }

    /// The time of the frame's events, which the commands' button times are measured against (`com_frameTime`).
    ///
    /// The host sets it each frame to the time of the last event it passed on.
    public var eventTime: Int32 = 0

    /// The latch the client tells how far a mouse count turns the view, or `nil` when the renderer doesn't latch.
    ///
    /// The host sets it to its link's latch. Each command the client builds sets its rates
    /// (``ViewLatch/setRates(yaw:pitch:)``), zero whenever the picture doesn't follow the player's own mouse.
    public var viewLatch: ViewLatch?

    /// The CD key: 16 characters, then 16 more for a mod whose user interface keeps its own (`cl_cdkey`).
    var cdKey = String(repeating: " ", count: 32)

    /// The protocol the client connects with: 68, as 1.32b, or 71 (design decision D-13).
    public var networkProtocol = NetworkProtocol.version68

    /// The environment variables `setenv` set, which the client reads before the process's.
    var environmentVariables: [String: String] = [:]

    /// The debug graph's last 1,024 values, a ring that ``graphPosition`` writes into (`values`, `cl_scrn.c`).
    var graphValues = [Float](repeating: 0, count: 1024)

    /// The place in ``graphValues`` of the next value (`current`, `cl_scrn.c`).
    var graphPosition: Int32 = 0

    /// The archives the server uses, from its system information (`fs_serverReferencedPaks` and their names).
    var serverArchives: [(checksum: Int32, name: String)] = []

    /// The lines typed before.
    var history = CommandHistory(visibleWidth: GameConsole.lineWidth)

    /// The chat line being typed.
    var chatField = EditField(visibleWidth: 30)

    /// A Boolean value that indicates whether chat goes to the team.
    var isTeamChat = false

    /// The player a chat line is told to, or -1 for everyone.
    var chatPlayer: Int32 = -1

    /// The movement keys and the mouse.
    var input = ClientInput()

    /// The cgame, bytecode or native, while it is loaded and not running.
    var clientGame: LoadedClientGame?

    /// The user interface, while it is loaded and not running.
    var userInterface: LoadedUserInterface?

    /// What answers the cgame's system calls.
    lazy var clientGameBridge = ClientGameBridge(client: self)

    /// What answers the user interface's system calls.
    lazy var userInterfaceBridge = UserInterfaceBridge(client: self)

    /// The collision map the cgame loaded.
    var world = ClientWorld()

    /// The films: the sixteen slots, their shared memory, and the console's full-screen film (`cl_cin.c`).
    var cinematics = CinematicTable()

    /// The arguments of the command that runs, which the modules read.
    var arguments = CommandArguments(tokenizing: "")

    /// A big configuration string that comes in pieces (`bigConfigString`).
    var bigConfigurationString = ""

    /// A Boolean value that indicates whether the server is pure, which forces modules to run translated.
    var isConnectedToPureServer = false

    /// A Boolean value that indicates whether a server runs in this process (`com_sv_running`).
    public var isServerRunning = false

    /// A Boolean value that indicates whether server and game commands stop the command buffer and wait for the
    /// host, which runs them on its server.
    ///
    /// The host sets it once it has registered the server's commands with ``registerServerCommands(_:)``. Without
    /// a host, as in tests of the client alone, a line no command took goes to the user interface and then to the
    /// connected server.
    public var routesCommandsToHost = false

    /// The command that stopped the command buffer for the host, until the host takes it.
    var hostRequest: HostRequest?

    /// The packets to send, for the host.
    private var outgoingPackets: [(packet: [UInt8], address: NetworkAddress)] = []

    /// The text printed since the host last took it.
    private var output = ""

    /// The script precompiler the cgame and user interface reach through their `PC_` calls, with its source
    /// handles and global defines (`l_precomp.c`).
    ///
    /// id's client shares the server's bot library; this one is the client's own (`Reference/DIFFERENCES.md`).
    /// `__DATE__` and `__TIME__` read the Mac's clock.
    lazy var precompiler = Precompiler(
        environment: ScriptEnvironment(files: files) { Int64(Date.now.timeIntervalSince1970) })

    /// Creates a client that has not started.
    ///
    /// - Parameters:
    ///   - files: The game's files.
    ///   - renderer: What draws.
    ///   - sound: What plays sounds.
    ///   - variables: The console variables, shared with the rest of the engine.
    ///   - environment: The clocks.
    ///   - translations: The modules translated to Swift, which run when `vm_cgame` or `vm_ui` is 2.
    public init(
        files: GameFileSystem, renderer: any SceneRenderer, sound: any SoundSystem,
        variables: ConsoleVariables = ConsoleVariables(), environment: ClientEnvironment = .stopped,
        translations: [any TranslatedModule.Type] = []
    ) {
        self.files = files
        self.renderer = renderer
        self.sound = sound
        self.variables = variables
        self.environment = environment
        self.translations = translations
    }

    /// Prints text on the console (`Com_Printf`).
    ///
    /// - Parameter text: The text, one scalar per byte.
    public func print(_ text: String) {
        output += text
        if variables.integer("cl_noprint") == 0 || variables["cl_noprint"] == nil {
            console.print(text, at: realTime)
        }
    }

    /// Prints text on the console when `developer` is set (`Com_DPrintf`).
    ///
    /// - Parameter text: The text.
    public func printDeveloper(_ text: String) {
        if variables.integer("developer") != 0 { print(text) }
    }

    /// Returns and forgets the text printed since the last call.
    ///
    /// - Returns: The text.
    public func takeOutput() -> String {
        shell.printVariableNotices()
        defer { output = "" }
        return output
    }

    /// Queues a packet for the host to send.
    ///
    /// - Parameters:
    ///   - packet: The packet's bytes.
    ///   - address: Where it goes.
    func send(_ packet: [UInt8], to address: NetworkAddress) { outgoingPackets.append((packet, address)) }

    /// Returns and forgets the packets to send.
    ///
    /// - Returns: The packets, oldest first, with where each goes.
    public func takeOutgoingPackets() -> [(packet: [UInt8], address: NetworkAddress)] {
        defer { outgoingPackets = [] }
        return outgoingPackets
    }
}
