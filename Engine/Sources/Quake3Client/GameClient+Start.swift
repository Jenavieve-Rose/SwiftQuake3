// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation

extension GameClient {
    /// The variables the client makes at start-up, with their default values and flags (`CL_Init`, `cl_main.c`).
    ///
    /// The values are those of id's code built for Linux, as the reference capture is: `m_filter` is 0 and
    /// `r_inGameVideo` 1.
    static let startVariables: [(name: String, value: String, flags: ConsoleVariableFlags)] = [
        ("cl_noprint", "0", []), ("cl_motd", "1", []), ("cl_timeout", "200", []), ("cl_timeNudge", "0", .temporary),
        ("cl_shownet", "0", .temporary), ("cl_showSend", "0", .temporary), ("cl_showTimeDelta", "0", .temporary),
        ("cl_freezeDemo", "0", .temporary), ("rconPassword", "", .temporary), ("activeAction", "", .temporary),
        ("timedemo", "0", []), ("cl_avidemo", "0", []), ("cl_forceavidemo", "0", []), ("rconAddress", "", []),
        ("cl_yawspeed", "140", .archive), ("cl_pitchspeed", "140", .archive), ("cl_anglespeedkey", "1.5", []),
        ("cl_maxpackets", "30", .archive), ("cl_packetdup", "1", .archive), ("cl_run", "1", .archive),
        ("sensitivity", "5", .archive), ("cl_mouseAccel", "0", .archive), ("cl_freelook", "1", .archive),
        ("cl_showmouserate", "0", []), ("cl_allowDownload", "0", .archive), ("cl_conXOffset", "0", []),
        ("r_inGameVideo", "1", .archive), ("cl_serverStatusResendTime", "750", []), ("cg_autoswitch", "1", .archive),
        ("m_pitch", "0.022", .archive), ("m_yaw", "0.022", .archive), ("m_forward", "0.25", .archive),
        ("m_side", "0.25", .archive), ("m_filter", "0", .archive), ("cl_motdString", "", .readOnly),
        ("cl_maxPing", "800", .archive), ("name", "UnnamedPlayer", [.userInfo, .archive]),
        ("rate", "3000", [.userInfo, .archive]), ("snaps", "20", [.userInfo, .archive]),
        ("model", "sarge", [.userInfo, .archive]), ("headmodel", "sarge", [.userInfo, .archive]),
        ("team_model", "james", [.userInfo, .archive]), ("team_headmodel", "*james", [.userInfo, .archive]),
        ("g_redTeam", "Stroggs", [.serverInfo, .archive]), ("g_blueTeam", "Pagans", [.serverInfo, .archive]),
        ("color1", "4", [.userInfo, .archive]), ("color2", "5", [.userInfo, .archive]),
        ("handicap", "100", [.userInfo, .archive]), ("teamtask", "0", .userInfo),
        ("sex", "male", [.userInfo, .archive]),
        ("cl_anonymous", "0", [.userInfo, .archive]), ("password", "", .userInfo),
        ("cg_predictItems", "1", [.userInfo, .archive]), ("cg_viewsize", "100", .archive),
    ]

    /// Starts the client: its console, input, variables, commands, renderer, sound and user interface
    /// (`CL_Init` and `CL_StartHunkUsers`, `cl_main.c`, as `Com_Init` calls them).
    ///
    /// ```swift
    /// let client = GameClient(files: files, renderer: renderer, sound: sound)
    /// try client.start()
    /// ```
    ///
    /// - Throws: `EngineError` when a variable can't be made or the user interface can't be loaded.
    public func start() throws(EngineError) {
        print("----- Client Initialization -----\n")
        try registerConsoleCommands()
        level = ClientLevel()
        state = .disconnected
        realTime = 0
        try registerInputCommands()
        for variable in Self.startVariables {
            try variables.register(variable.name, defaultValue: variable.value, flags: variable.flags)
        }
        try registerClientCommands()
        print("----- Initializing Renderer ----\n")
        print("-------------------------------\n")
        try setVariable("cl_paused", to: "0")
        for name in ["timegraph", "debuggraph", "graphheight", "graphscale", "graphshift"] {
            let value = name == "graphheight" ? "32" : name == "graphscale" ? "1" : "0"
            try variables.register(name, defaultValue: value, flags: .cheat)
        }
        isScreenReady = true
        try shell.executeCommandBuffer()
        try setVariable("cl_running", to: "1")
        print("----- Client Initialization Complete -----\n")
        try startHunkUsers()
    }

    /// Adds the console's variables and commands (`Con_Init`, `cl_console.c`).
    ///
    /// - Throws: `EngineError` when a variable can't be made.
    private func registerConsoleCommands() throws(EngineError) {
        try variables.register("con_notifytime", defaultValue: "3")
        try variables.register("scr_conspeed", defaultValue: "3")
        consoleField.clear()
        shell.addCommand("toggleconsole") { _, client in client.toggleConsole() }
        for (number, name) in ["messagemode", "messagemode2", "messagemode3", "messagemode4"].enumerated() {
            shell.addCommand(name) { _, client throws(EngineError) in try client.openChat(mode: number + 1) }
        }
        shell.addCommand("clear") { _, client in client.console.clear() }
        shell.addCommand("condump") { arguments, client in client.dumpConsole(arguments) }
    }

    /// Adds the client's commands (`CL_Init`).
    ///
    /// - Throws: Nothing yet; the signature leaves room for commands that make variables.
    private func registerClientCommands() throws(EngineError) {
        shell.addCommand("cmd") { arguments, client throws(EngineError) in try client.forwardToServer(arguments) }
        shell.addCommand("configstrings") { _, client in client.listConfigurationStrings() }
        shell.addCommand("clientinfo") { _, client in client.printClientInformation() }
        shell.addCommand("snd_restart") { _, client throws(EngineError) in try client.restartSound() }
        shell.addCommand("vid_restart") { _, client throws(EngineError) in try client.restartVideo() }
        shell.addCommand("disconnect") { _, client throws(EngineError) in try client.disconnectCommand() }
        shell.addCommand("record") { arguments, client throws(EngineError) in try client.record(arguments) }
        shell.addCommand("demo") { arguments, client throws(EngineError) in try client.playDemo(arguments) }
        shell.addCommand("cinematic") { arguments, client throws(EngineError) in
            try client.playCinematicCommand(arguments)
        }
        shell.addCommand("stoprecord") { _, client throws(EngineError) in try client.stopRecording() }
        shell.addCommand("connect") { arguments, client throws(EngineError) in try client.connect(arguments) }
        shell.addCommand("reconnect") { _, client throws(EngineError) in try client.reconnect() }
        for name in ["localservers", "globalservers", "ping", "serverstatus"] {
            shell.addCommand(name) { _, client in client.print("Server lists come with the master servers.\n") }
        }
        shell.addCommand("rcon") { arguments, client in client.remoteCommand(arguments) }
        shell.addCommand("setenv") { arguments, client in client.setEnvironment(arguments) }
        shell.addCommand("showip") { _, _ in }
        shell.addCommand("fs_openedList") { _, client in
            client.print("Opened PK3 Names: \(client.files.archiveNames)\n")
        }
        shell.addCommand("fs_referencedList") { _, client in
            client.print("Referenced PK3 Names: \(client.files.neededArchiveNames)\n")
        }
        shell.addCommand("model") { arguments, client throws(EngineError) in try client.setModel(arguments) }
    }

    /// Starts what the hunk held in id's engine and a level clears: the renderer, the sound system and the user
    /// interface (`CL_StartHunkUsers`).
    ///
    /// - Throws: `EngineError` when the user interface can't be loaded.
    func startHunkUsers() throws(EngineError) {
        if !isRendererStarted {
            isRendererStarted = true
            configuration = renderer.beginRegistration()
            characterShader = renderer.registerShader("gfx/2d/bigchars", hasMipmaps: true)
            whiteShader = renderer.registerShader("white", hasMipmaps: true)
            consoleShader = renderer.registerShader("console", hasMipmaps: true)
            consoleField.visibleWidth = Int(configuration.width / Self.smallCharacterWidth - 2)
            if let error = renderer.takeError() { throw error }
        }
        if !isSoundStarted {
            isSoundStarted = true
            sound.start()
        }
        if !isSoundRegistered {
            isSoundRegistered = true
            sound.beginRegistration()
        }
        if !isUserInterfaceStarted {
            isUserInterfaceStarted = true
            try startUserInterface()
        }
    }

    /// Ends the cgame, the user interface and the renderer's level (`CL_ShutdownAll`).
    ///
    /// - Throws: `EngineError` when a module fails while it ends.
    func shutdownAll() throws(EngineError) {
        sound.disable()
        try shutdownClientGame()
        try shutdownUserInterface()
        renderer.shutdown(destroyingWindow: false)
        isUserInterfaceStarted = false
        isClientGameStarted = false
        isRendererStarted = false
        isSoundRegistered = false
    }

    /// Ends everything a level loaded and starts the renderer, sound and user interface again (`CL_FlushMemory`).
    ///
    /// Without a server in this process the collision map goes too, as `Hunk_Clear` and `CM_ClearMap` do; id's
    /// `Hunk_Clear` says so on the console, and so does this.
    ///
    /// - Throws: `EngineError` when the user interface can't be loaded again.
    func flushMemory() throws(EngineError) {
        try shutdownAll()
        if !isServerRunning {
            try closeAllCinematics()
            print("Hunk_Clear: reset the hunk ok\n")
            world.clear()
        }
        try startHunkUsers()
    }
}
