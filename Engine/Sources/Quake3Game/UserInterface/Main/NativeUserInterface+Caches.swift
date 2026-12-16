// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// Loads every menu's media, for the build scripts (`UI_Cache_f`, `ui_atoms.c`).
    ///
    /// The calls follow id's list in order; menus with no cache function of their own register their art here.
    ///
    /// ```swift
    /// try ui.cacheAllMenus()   // the ui_cache console command
    /// ```
    ///
    /// - Throws: ``EngineError/drop(_:)`` when a sound cannot be registered.
    mutating func cacheAllMenus() throws(EngineError) {
        cacheMainMenu()
        registerPictures([MenuArt.inGameFrame])  // InGame_Cache
        cacheConfirmMenu()
        try cachePlayerModelMenu()
        cachePlayerSettingsMenu()
        registerPictures(MenuArt.backAndFrames)  // Controls_Cache
        registerPictures(MenuArt.demos)
        registerPictures(MenuArt.backAndFrames)  // UI_CinematicsMenu_Cache
        cachePreferencesMenu()
        registerPictures(MenuArt.framesAndBack)  // ServerInfo_Cache
        registerPictures(MenuArt.specifyServer)
        registerPictures(MenuArt.arenaServers)
        cacheStartServerMenu()
        registerPictures(MenuArt.serverOptions)
        registerPictures(MenuArt.framesAndBack)  // DriverInfo_Cache
        registerPictures(MenuArt.graphicsOptions)
        registerPictures(MenuArt.framesAndBack)  // UI_DisplayOptionsMenu_Cache
        registerPictures(MenuArt.framesAndBack)  // UI_SoundOptionsMenu_Cache
        registerPictures(MenuArt.framesAndBack)  // UI_NetworkOptionsMenu_Cache
        try cacheSinglePlayerLevelMenu()
        try cacheSinglePlayerSkillMenu()
        try cacheSinglePlayerPostgameMenu()
        registerPictures([MenuArt.cutFrame])  // TeamMain_Cache
        registerPictures(MenuArt.addBots)
        registerPictures(MenuArt.removeBots)
        cacheSetupMenu()
        registerPictures(MenuArt.botSelect)
        cacheCDKeyMenu()
        cacheModsMenu()
    }

    /// Registers pictures without mipmaps, one after another.
    ///
    /// - Parameter names: The pictures, in the order id registers them.
    func registerPictures(_ names: [String]) {
        for name in names { _ = services.registerShaderWithoutMipmaps(name) }
    }

    /// Loads the main menu's banner model (`MainMenu_Cache`, `ui_menu.c`).
    mutating func cacheMainMenu() {
        mainMenuState.bannerModel = services.registerModel(MenuArt.mainBanner)
    }

    /// Loads the confirmation frame (`ConfirmMenu_Cache`, `ui_confirm.c`).
    func cacheConfirmMenu() {
        registerPictures([MenuArt.cutFrame])
    }

    /// Loads the CD-key menu's pictures (`UI_CDKeyMenu_Cache`, `ui_cdkey.c`).
    func cacheCDKeyMenu() {
        registerPictures(MenuArt.cdKey)
    }

    /// Loads the setup menu's pictures (`UI_SetupMenu_Cache`, `ui_setup.c`).
    func cacheSetupMenu() {
        registerPictures(MenuArt.backAndFrames)
    }

    /// Loads the mods menu's pictures (`UI_ModsMenu_Cache`, `ui_mods.c`).
    func cacheModsMenu() {
        registerPictures(MenuArt.mods)
    }

    /// Loads the player settings menu's pictures and keeps the effect colours' handles
    /// (`PlayerSettings_Cache`, `ui_playersettings.c`).
    mutating func cachePlayerSettingsMenu() {
        registerPictures(MenuArt.playerSettings)
        playerSettings.effectsBase = services.registerShaderWithoutMipmaps(MenuArt.effectsBase)
        playerSettings.effects = MenuArt.effects.map { services.registerShaderWithoutMipmaps($0) }
    }

    /// Loads the preferences menu's pictures and keeps its ten crosshairs (`Preferences_Cache`,
    /// `ui_preferences.c`).
    mutating func cachePreferencesMenu() {
        registerPictures(MenuArt.framesAndBack)
        preferencesCrosshairs = (UInt8(ascii: "a")...UInt8(ascii: "j")).map { letter in
            services.registerShaderWithoutMipmaps("gfx/2d/crosshair" + String(gameBytes: [letter]))
        }
    }

    /// Loads the player model menu's pictures and every model's icon (`PlayerModel_Cache` and
    /// `PlayerModel_BuildList`, `ui_playermodel.c`).
    ///
    /// The icons are kept, on their first page, for the menu. The build scripts also load each skin's victory
    /// announcement.
    ///
    /// - Throws: ``EngineError/drop(_:)`` when an announcement cannot be registered.
    mutating func cachePlayerModelMenu() throws(EngineError) {
        registerPictures(MenuArt.playerModel)
        let isPrecaching = services.variableValue("com_buildscript") != 0
        let maximumModels = 256
        var icons: [String] = []
        for folder in services.listFiles(in: "models/players", extension: "/", capacity: 2048) {
            guard icons.count < maximumModels else { break }
            var name = folder.gameBytes
            if name.last == UInt8(ascii: "/") { name.removeLast() }
            let directory = String(gameBytes: name)
            if directory == "." || directory == ".." { continue }
            let files = services.listFiles(in: "models/players/" + directory, extension: "tga", capacity: 2048)
            for file in files {
                guard icons.count < maximumModels else { break }
                let skin = Self.strippingExtension(file)
                if String(gameBytes: Array(skin.gameBytes.prefix(5))).matchesIgnoringCase("icon_") {
                    let icon = "models/players/\(directory)/\(skin)".gameBytes.prefix(127)
                    icons.append(String(gameBytes: Array(icon)))
                }
                if isPrecaching {
                    _ = try services.registerSound("sound/player/announce/\(skin)_wins.wav", isCompressed: false)
                }
            }
        }
        playerModels.icons = icons
        playerModels.page = 0
        let perPage = Int32(Self.modelsPerPage)
        playerModels.pageCount = Int32(icons.count) / perPage + (Int32(icons.count) % perPage != 0 ? 1 : 0)
        registerPictures(icons)
    }

    /// Returns a name up to its first dot (`COM_StripExtension`, `q_shared.c`).
    ///
    /// - Parameter name: A file name.
    /// - Returns: The bytes before the first `.`, or the whole name.
    static func strippingExtension(_ name: String) -> String {
        String(gameBytes: Array(name.gameBytes.prefix { $0 != UInt8(ascii: ".") }))
    }

    /// Loads the server start menu's pictures, and every arena's level shot for the build scripts
    /// (`StartServer_Cache`, `ui_startserver.c`).
    ///
    /// The menu's map list itself is built when the menu opens, in its own chunk.
    func cacheStartServerMenu() {
        registerPictures(MenuArt.startServer)
        guard services.variableValue("com_buildscript") != 0 else { return }
        for arena in gameInformation.arenas {
            let map = (arena.value(forKey: "map") ?? "").gameBytes.prefix(15).map(\.uppercasedASCII)
            _ = services.registerShaderWithoutMipmaps("levelshots/" + String(gameBytes: Array(map)))
        }
    }

    /// Loads the level menu's pictures and medals, keeping the medals' sounds and the frames and marks the
    /// menu draws itself in ``levelMenu`` (`UI_SPLevelMenu_Cache`, `ui_splevel.c`).
    ///
    /// - Throws: ``EngineError/drop(_:)`` when a medal sound cannot be registered.
    mutating func cacheSinglePlayerLevelMenu() throws(EngineError) {
        registerPictures(MenuArt.singlePlayerLevel)
        for (index, (picture, sound)) in zip(MenuArt.medals, MenuArt.medalSounds).enumerated() {
            _ = services.registerShaderWithoutMipmaps(picture)
            levelMenu.awardSounds[index] = try services.registerSound(sound, isCompressed: false)
        }
        levelMenu.selectedPicture = services.registerShaderWithoutMipmaps(MenuArt.singlePlayerLevelHandles[0])
        levelMenu.focusPicture = services.registerShaderWithoutMipmaps(MenuArt.singlePlayerLevelHandles[1])
        for (index, name) in MenuArt.levelComplete.enumerated() {
            levelMenu.completePictures[index] = services.registerShaderWithoutMipmaps(name)
        }
    }

    /// Loads the difficulty menu's pictures and sounds, keeping the skills' marks and the two sounds in
    /// ``skillMenu`` (`UI_SPSkillMenu_Cache`, `ui_spskill.c`).
    ///
    /// - Throws: ``EngineError/drop(_:)`` when a sound cannot be registered.
    mutating func cacheSinglePlayerSkillMenu() throws(EngineError) {
        let count = MenuArt.levelComplete.count
        registerPictures(Array(MenuArt.singlePlayerSkill.dropLast(count)))
        for (index, name) in MenuArt.levelComplete.enumerated() {
            skillMenu.skillPictures[index] = services.registerShaderWithoutMipmaps(name)
        }
        skillMenu.nightmareSound = try services.registerSound(MenuArt.singlePlayerSkillSounds[0], isCompressed: false)
        skillMenu.silenceSound = try services.registerSound(MenuArt.singlePlayerSkillSounds[1], isCompressed: false)
    }

    /// Loads the postgame menu's pictures and medals, and its music for the build scripts
    /// (`UI_SPPostgameMenu_Cache`, `ui_sppostgame.c`).
    ///
    /// - Throws: ``EngineError/drop(_:)`` when a sound cannot be registered.
    func cacheSinglePlayerPostgameMenu() throws(EngineError) {
        let isBuildScript = services.variableValue("com_buildscript") != 0
        registerPictures(MenuArt.singlePlayerPostgame)
        for (picture, sound) in zip(MenuArt.medals, MenuArt.medalSounds) {
            _ = services.registerShaderWithoutMipmaps(picture)
            _ = try services.registerSound(sound, isCompressed: false)
        }
        guard isBuildScript else { return }
        for sound in MenuArt.singlePlayerPostgameScriptSounds {
            _ = try services.registerSound(sound, isCompressed: false)
        }
    }
}
