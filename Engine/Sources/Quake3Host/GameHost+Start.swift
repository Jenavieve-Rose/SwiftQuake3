// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
public import Quake3Client
import Quake3Commands
public import Quake3FileSystem
public import Quake3Foundation
import Quake3Networking
import Quake3Server
public import Quake3VM

/// What the host needs to start, apart from the renderer and the sound system.
///
/// ```swift
/// let setup = HostSetup(files: files, link: link, commandLine: "+map q3dm1")
/// ```
public struct HostSetup: Sendable {
    /// The game's files.
    public var files: GameFileSystem

    /// The channel to the app.
    public var link: HostLink

    /// The command line: `+` commands and `set` lines, as `Com_ParseCommandLine` (`common.c`) splits them.
    public var commandLine: String

    /// The modules translated to Swift, which run when `vm_game`, `vm_cgame` or `vm_ui` is 2.
    public var translations: [any TranslatedModule.Type]

    /// The source of checksum feeds for new levels (`sv.checksumFeed`), which tests fix.
    public var checksumFeed: @Sendable () -> Int32

    /// Creates a setup.
    ///
    /// - Parameters:
    ///   - files: The game's files.
    ///   - link: The channel to the app, whose clock the engine reads.
    ///   - commandLine: The command line.
    ///   - translations: The modules translated to Swift.
    ///   - checksumFeed: The source of checksum feeds; by default random, as `rand()` mixed with the clock was.
    public init(
        files: GameFileSystem, link: HostLink, commandLine: String = "",
        translations: [any TranslatedModule.Type] = [],
        checksumFeed: @escaping @Sendable () -> Int32 = { Int32.random(in: .min ... .max) }
    ) {
        self.files = files
        self.link = link
        self.commandLine = commandLine
        self.translations = translations
        self.checksumFeed = checksumFeed
    }
}

extension GameHost {
    /// The engine's own variables (`Com_Init`, `common.c`), with `com_parallel` (design decision D-11).
    ///
    /// `com_maxfps` starts at 0, no limit, where id's started at 85 (owner's call, 17 December 2026): frames are
    /// limited by the display's refresh only when `r_swapInterval` asks for it (``run()``).
    static let engineVariables: [(name: String, value: String, flags: ConsoleVariableFlags)] = [
        ("com_maxfps", "0", .archive), ("com_blood", "1", .archive), ("developer", "0", .temporary),
        ("logfile", "0", .temporary), ("timescale", "1", [.cheat, .systemInfo]), ("fixedtime", "0", .cheat),
        ("com_showtrace", "0", .cheat), ("com_dropsim", "0", .cheat), ("viewlog", "0", .cheat),
        ("com_speeds", "0", []), ("timedemo", "0", .cheat), ("com_cameraMode", "0", .cheat),
        ("cl_paused", "0", .readOnly), ("sv_paused", "0", .readOnly), ("sv_running", "0", .readOnly),
        ("cl_running", "0", .readOnly), ("com_buildScript", "0", []), ("com_introplayed", "0", .archive),
        ("com_parallel", "1", .archive),
    ]

    /// The renderer's quality settings the app starts at, made before the renderer makes them with id's defaults.
    ///
    /// Owner's call, 17 December 2026: the app starts at the best quality. Textures keep their full size
    /// (`r_picmip` 0, id's default 1) and blend between mip levels (`GL_LINEAR_MIPMAP_LINEAR`, id's
    /// `GL_LINEAR_MIPMAP_NEAREST`); mipmapped textures are filtered 16 times anisotropically and pixels have 4
    /// samples, the most an Apple GPU draws with. Those three use ioquake3's names; 1.32b had neither. Fog is lit
    /// and volumetric (`r_fog 2`, owner's call of the same day, doc D-21; the renderer's default is id's fog), and
    /// models cast shadow-mapped shadows (`cg_shadows 4`, owner's call of the same day, doc D-22; id's default 1 is
    /// a blob). The native menus show the port's own settings pages (`ui_extendedOptions 1`, owner's call of the same
    /// day, doc D-24; unset, they are id's). The renderer turns the player's view by the mouse movement that comes
    /// after the frame took its events (`r_lateLatch 1`, owner's call, 18 December 2026; the renderer's default 0 is
    /// id's). A value the configuration file sets wins over these, as over any default.
    static let qualityVariables: [(name: String, value: String, flags: ConsoleVariableFlags)] = [
        ("r_picmip", "0", [.archive, .latched]), ("r_textureMode", "GL_LINEAR_MIPMAP_LINEAR", .archive),
        ("r_ext_texture_filter_anisotropic", "1", [.archive, .latched]),
        ("r_ext_max_anisotropy", "16", [.archive, .latched]), ("r_ext_multisample", "4", [.archive, .latched]),
        ("r_fog", "2", [.archive, .latched]), ("cg_shadows", "4", .archive),
        ("ui_extendedOptions", "1", .archive), ("r_lateLatch", "1", .archive),
    ]

    /// The server's commands, which the client's command buffer hands to the host (`SV_AddOperatorCommands`,
    /// `sv_ccmds.c`).
    static let serverCommands = [
        "heartbeat", "kick", "banUser", "banClient", "clientkick", "status", "serverinfo", "systeminfo", "dumpuser",
        "map_restart", "sectorlist", "map", "devmap", "spmap", "spdevmap", "killserver",
    ]

    /// Starts the engine: variables, commands, the configuration files, the server and the client, then the command
    /// line's commands or the intro films (`Com_Init`, `common.c`).
    ///
    /// The renderer and the sound system are made on the client actor by the caller, which is why the method is
    /// isolated to it.
    ///
    /// ```swift
    /// let host = try await GameHost.start(setup, renderer: renderer, sound: sound) { client throws(EngineError) in
    ///     try sound.attach(to: client)
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - setup: The files, the link, the command line and the translated modules.
    ///   - renderer: What draws.
    ///   - sound: What plays sounds.
    ///   - attach: Called with the client after the configuration files and the server's start, just before the
    ///     client starts, where `CL_Init` made the renderer's and the sound system's variables and commands
    ///     (`R_Register`, `S_Init`); a latched variable the files set then takes its value at once.
    /// - Returns: The host, ready for its first frame.
    /// - Throws: `EngineError` when a step of start-up fails; the engine can't run then.
    public static func start(
        _ setup: HostSetup, renderer: any SceneRenderer, sound: any SoundSystem,
        attach: (GameClient) throws(EngineError) -> Void = { _ in }
    ) async throws(EngineError) -> GameHost {
        let link = setup.link
        var startup = StartupLine(setup.commandLine)
        let client = GameClient(
            files: setup.files, renderer: renderer, sound: sound,
            environment: ClientEnvironment(milliseconds: { link.milliseconds() }), translations: setup.translations)
        client.viewLatch = link.viewLatch
        var shell = client
        shell.print("\(EngineIdentity.banner) MACOS-arm64\n")
        shell.registerVariableCommands()
        shell.registerCommands()
        try startup.setVariables(in: &client.variables)
        try startup.setVariables(named: "developer", in: &client.variables)
        shell.registerKeyCommands()
        shell.registerFileCommands()
        let isSafe = startup.takeSafeMode()
        shell.addCommandText("exec default.cfg\n")
        if !isSafe { shell.addCommandText("exec \(Configuration.fileName)\n") }
        shell.addCommandText("exec autoexec.cfg\n")
        try shell.executeCommandBuffer()
        try startup.setVariables(in: &client.variables)
        try client.variables.register("dedicated", defaultValue: "0", flags: .latched)
        client.variables.modifiedFlags.remove(.archive)
        for variable in engineVariables {
            try client.variables.register(variable.name, defaultValue: variable.value, flags: variable.flags)
        }
        try client.variables.register(
            "version", defaultValue: EngineIdentity.banner, flags: [.readOnly, .serverInfo])
        try shell.registerVMCommands()
        // Owner's call, 17 December 2026: a game in the app is unpure unless the player says otherwise, so that
        // it runs the native cgame and ui, which a pure server forbids (`cl_cgame.c`). id's default was 1.
        try client.variables.register("sv_pure", defaultValue: "0", flags: .systemInfo)
        for variable in Self.qualityVariables {
            try client.variables.register(variable.name, defaultValue: variable.value, flags: variable.flags)
        }

        let loopback = LoopbackTransport()
        let environment = ServerEnvironment(
            milliseconds: { link.milliseconds() }, now: { .now }, checksumFeed: setup.checksumFeed)
        let server = try await ServerHost(
            variables: client.variables, files: setup.files, environment: environment,
            translations: setup.translations, loopback: loopback)
        client.variables = server.startVariables
        let host = GameHost(client: client, server: server, files: setup.files, link: link, loopback: loopback)
        host.registerCommands()

        try attach(client)
        try client.start()
        host.frameTime = link.milliseconds()
        if !startup.addCommands(to: &shell) { try client.queueIntroduction() }
        try client.variables.set("r_uiFullScreen", to: "1")
        try client.variables.set("ui_singlePlayerActive", to: "0")
        shell.print("--- Common Initialization Complete ---\n")
        host.publishStatus()
        return host
    }

    /// Adds the server's commands and the host's own (`quit`, `writeconfig`, and `error` with `developer` set),
    /// and has the client hand server, game and host commands to the host.
    private func registerCommands() {
        client.registerServerCommands(Self.serverCommands)
        var names = ["quit", "writeconfig"]
        if client.variables.integer("developer") != 0 { names.append("error") }
        client.registerHostCommands(names)
        client.routesCommandsToHost = true
    }

    /// Runs one of the host's own commands.
    ///
    /// - Parameter arguments: The command line.
    /// - Throws: `EngineError.drop` or `EngineError.fatal` for `error`, which tests the recovery.
    func runHostCommand(_ arguments: CommandArguments) throws(EngineError) {
        switch arguments[0].lowercasedASCII {
        case "quit": isQuitRequested = true
        case "writeconfig": writeConfiguration(arguments)
        // Com_Error_f: a drop with an argument, a fatal error without.
        case "error": throw arguments.count > 1 ? .drop("Testing drop error") : .fatal("Testing fatal error")
        default: break
        }
    }

    /// Writes the bindings and archived variables to a file of the player's choosing (`Com_WriteConfig_f`).
    ///
    /// - Parameter arguments: The command line: `writeconfig <filename>`.
    private func writeConfiguration(_ arguments: CommandArguments) {
        guard arguments.count == 2 else { return client.print("Usage: writeconfig <filename>\n") }
        var name = arguments[1]
        if !name.lowercasedASCII.hasSuffix(".cfg") { name += ".cfg" }
        client.print("Writing \(name).\n")
        let configuration = Configuration(bindings: client.bindings, variables: client.variables)
        if !files.save(configuration.text.gameBytes, to: name) { client.print("Couldn't write \(name).\n") }
    }
}
