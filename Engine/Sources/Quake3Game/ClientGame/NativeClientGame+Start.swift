// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation

extension NativeClientGame {
    /// Loads everything the level needs and reads the game state (`CG_Init`, `cg_main.c`).
    ///
    /// The order is id's, because each step leaves calls on the renderer and the sound system: the fonts, the
    /// console variables and commands, the game state, the collision map, the sounds, the graphics, the players,
    /// then the music. Between steps the loading screen is drawn, which calls back into the module.
    ///
    /// ```swift
    /// try cgame.start(serverMessageNumber: 41, serverCommandSequence: 3, clientNumber: 0)
    /// ```
    ///
    /// - Parameters:
    ///   - serverMessageNumber: The number of the snapshot the client has reached.
    ///   - serverCommandSequence: The number of the last server command the client has.
    ///   - clientNumber: The client the snapshots are for.
    /// - Throws: `EngineError.drop(_:)` when the server runs another game, or a file is malformed.
    mutating func start(
        serverMessageNumber: Int32, serverCommandSequence: Int32, clientNumber: Int32
    ) throws(EngineError) {
        level = ClientGameLevel()
        view = ClientGameView()
        screen = ClientGameScreen()
        entities = [ClientEntity](repeating: ClientEntity(), count: Self.entityCount + 1)
        weapons = [WeaponInformation](repeating: WeaponInformation(), count: Self.weaponCount)
        items = [ItemInformation](repeating: ItemInformation(), count: Self.itemCount)

        view.clientNumber = clientNumber
        level.processedSnapshotNumber = serverMessageNumber
        level.serverCommandSequence = serverCommandSequence

        level.media.shaders.charactersShader = services.registerShader("gfx/2d/bigchars", hasMipmaps: true)
        level.media.shaders.whiteShader = services.registerShader("white", hasMipmaps: true)
        level.media.shaders.proportionalCharactersShader =
            services.registerShader("menu/art/font1_prop.tga", hasMipmaps: false)
        level.media.shaders.proportionalGlowShader =
            services.registerShader("menu/art/font1_prop_glo.tga", hasMipmaps: false)
        level.media.shaders.proportionalBigShader = services.registerShader(
            "menu/art/font2_prop.tga", hasMipmaps: false)

        try registerVariables()
        registerConsoleCommands()

        view.weaponSelect = Int32(Weapon.machineGun.rawValue)
        level.redFlag = -1
        level.blueFlag = -1
        level.flagStatus = -1

        level.screenSize = services.screenSize()
        level.screenXScale = Float(level.screenSize.width) / 640
        level.screenYScale = Float(level.screenSize.height) / 480

        level.configurationStrings = services.configurationStrings()
        let version = configurationString(GameConfigurationStrings.gameVersion)
        if version != GameConfigurationStrings.gameVersionText {
            throw error(
                "Client/Server game mismatch: %s/%s", .string(GameConfigurationStrings.gameVersionText),
                .string(version))
        }
        level.levelStartTime = configurationString(GameConfigurationStrings.levelStartTime).bytecodeInteger
        try parseServerInformation()

        try showLoading("collision map")
        try services.loadMap(level.mapName)

        view.isLoading = true
        try showLoading("sounds")
        try registerSounds()
        try showLoading("graphics")
        try registerGraphics()
        try showLoading("clients")
        try registerClients()
        view.isLoading = false

        clearLocalEntities()
        clearMarks()
        view.infoScreenText = ""
        setConfigurationValues()
        startMusic()
        try showLoading("")
        changeShaderState()
        services.clearLoopingSounds(killingAll: true)
    }

    /// Registers the module's console variables in the order of `cvarTable`, then the player model's
    /// (`CG_RegisterCvars`, `cg_main.c`).
    ///
    /// - Throws: `EngineError` when the client refuses a variable.
    mutating func registerVariables() throws(EngineError) {
        for setting in ClientGameSetting.allCases {
            let row = setting.row
            settings[setting.rawValue] = try services.registerVariable(
                named: row.name, defaultValue: row.defaultValue, flags: row.flags)
        }
        level.isLocalServer = services.variableText("sv_running").bytecodeInteger != 0
        forceModelModificationCount = variable(.forceModel).modificationCount

        let flags: ConsoleVariableFlags = [.userInfo, .archive]
        _ = try services.registerVariable(named: "model", defaultValue: Self.defaultModel, flags: flags)
        _ = try services.registerVariable(named: "headmodel", defaultValue: Self.defaultModel, flags: flags)
        _ = try services.registerVariable(named: "team_model", defaultValue: Self.defaultModel, flags: flags)
        _ = try services.registerVariable(named: "team_headmodel", defaultValue: Self.defaultModel, flags: flags)
    }

    /// Brings every console variable up to date, and acts on a changed team overlay or forced model
    /// (`CG_UpdateCvars`, `cg_main.c`).
    ///
    /// The team overlay is always turned on in the end, as in 1.32b (id's "E3 HACK").
    ///
    /// - Throws: `EngineError` when the client refuses an update, or a player's files are malformed.
    mutating func updateVariables() throws(EngineError) {
        for index in settings.indices {
            try services.update(&settings[index])
        }
        let overlay = variable(.drawTeamOverlay)
        if drawTeamOverlayModificationCount != overlay.modificationCount {
            drawTeamOverlayModificationCount = overlay.modificationCount
            try services.setVariable("teamoverlay", to: overlay.integer > 0 ? "1" : "0")
            try services.setVariable("teamoverlay", to: "1")
        }
        let forceModel = variable(.forceModel)
        if forceModelModificationCount != forceModel.modificationCount {
            forceModelModificationCount = forceModel.modificationCount
            for client in 0..<Int32(Self.clientCount)
            where !configurationString(GameConfigurationStrings.players + Int(client)).isEmpty {
                try newClientInformation(client)
            }
        }
    }

    /// Returns a configuration string as the module last read the game state (`CG_ConfigString`, `cg_main.c`).
    ///
    /// - Parameter index: The string's number, from 0 to 1,023.
    /// - Returns: The string, empty when unset or when `index` is out of range.
    func configurationString(_ index: Int) -> String {
        guard index >= 0, Int(index) < level.configurationStrings.count else { return "" }
        return level.configurationStrings[Int(index)]
    }

    /// Returns an argument of the command being run (`CG_Argv`, `cg_main.c`).
    ///
    /// - Parameter index: The argument's number, 0 for the command's name.
    /// - Returns: The argument, or the empty string past the last.
    func argument(_ index: Int) -> String { services.argument(index) }

    /// Starts the level's music from `CS_MUSIC`: an introduction and a loop (`CG_StartMusic`, `cg_main.c`).
    func startMusic() {
        var tokenizer = ScriptTokenizer(configurationString(GameConfigurationStrings.music))
        let introduction = Self.limited(tokenizer.next(allowingLineBreaks: true) ?? "", to: Self.pathCapacity)
        let loop = Self.limited(tokenizer.next(allowingLineBreaks: true) ?? "", to: Self.pathCapacity)
        services.startBackgroundTrack(introduction: introduction, loop: loop)
    }

    /// Returns text cut to fit id's buffer, as `Q_strncpyz` does.
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - capacity: The buffer's size, terminating zero included.
    /// - Returns: The first `capacity - 1` bytes of `text`.
    static func limited(_ text: String, to capacity: Int) -> String {
        let bytes = Array(text.gameBytes)
        guard bytes.count >= capacity else { return text }
        return String(gameBytes: bytes.prefix(capacity - 1))
    }

    /// The model a player gets when they name none (`DEFAULT_MODEL`, `cg_local.h`).
    static let defaultModel = "sarge"

    /// The size of id's buffers for paths, terminating zero included (`MAX_QPATH`, `q_shared.h`).
    static let pathCapacity = 64

    /// The number of client slots (`MAX_CLIENTS`, `q_shared.h`).
    static let clientCount = 64
}
