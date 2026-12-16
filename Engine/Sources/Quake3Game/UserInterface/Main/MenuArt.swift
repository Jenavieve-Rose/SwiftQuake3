// SPDX-License-Identifier: GPL-2.0-or-later

/// The pictures each menu loads in its `*_Cache` function, in the order id registers them.
///
/// `UI_Cache_f` (`ui_main.c`) loads every menu's media for the build scripts, and each menu loads its own when it
/// opens. The names come from the `ART_*` definitions at the top of each `q3_ui` file; a menu whose cache does more
/// than register pictures (a loop over files, sounds, handles it keeps) has the pictures here and the rest in
/// ``NativeUserInterface/cacheAllMenus()``.
///
/// ```swift
/// for name in MenuArt.setup { _ = services.registerShaderWithoutMipmaps(name) }
/// ```
enum MenuArt {
    /// The main menu's banner model (`MAIN_BANNER_MODEL`, `ui_menu.c`).
    static let mainBanner = "models/mapobjects/banner/banner5.md3"

    /// The frame of the confirmation, team and CD-key menus (`menu/art/cut_frame`).
    static let cutFrame = "menu/art/cut_frame"

    /// The frame of the in-game menu (`INGAME_FRAME`, `ui_ingame.c`).
    static let inGameFrame = "menu/art/addbotframe"

    /// The player model menu's pictures (`playermodel_artlist`, `ui_playermodel.c`).
    static let playerModel = [
        "menu/art/back_0", "menu/art/back_1", "menu/art/opponents_select", "menu/art/opponents_selected",
        "menu/art/frame1_l", "menu/art/frame1_r", "menu/art/player_models_ports", "menu/art/gs_arrows_0",
        "menu/art/gs_arrows_l", "menu/art/gs_arrows_r",
    ]

    /// The player settings menu's pictures before its effect colours (`PlayerSettings_Cache`, `ui_playersettings.c`).
    static let playerSettings = [
        "menu/art/frame2_l", "menu/art/frame1_r", "menu/art/model_0", "menu/art/model_1", "menu/art/back_0",
        "menu/art/back_1",
    ]

    /// The bar under the player's effect colours (`ART_FX_BASE`, `ui_playersettings.c`).
    static let effectsBase = "menu/art/fx_base"

    /// The seven effect colours in the menu's order: red, yellow, green, teal, blue, cyan, white
    /// (`ui_playersettings.c`).
    static let effects = [
        "menu/art/fx_red", "menu/art/fx_yel", "menu/art/fx_grn", "menu/art/fx_teal", "menu/art/fx_blue",
        "menu/art/fx_cyan", "menu/art/fx_white",
    ]

    /// The frames and back button that the controls, films, sound, network, display and setup menus share
    /// (their `*_Cache` functions list them in this order or the next).
    static let backAndFrames = ["menu/art/back_0", "menu/art/back_1", "menu/art/frame2_l", "menu/art/frame1_r"]

    /// The same four pictures, frames first (`Preferences_Cache`, the server information menus, the display, sound
    /// and network options).
    static let framesAndBack = ["menu/art/frame2_l", "menu/art/frame1_r", "menu/art/back_0", "menu/art/back_1"]

    /// The demo menu's pictures (`Demos_Cache`, `ui_demo2.c`).
    static let demos = [
        "menu/art/back_0", "menu/art/back_1", "menu/art/play_0", "menu/art/play_1", "menu/art/frame2_l",
        "menu/art/frame1_r", "menu/art/arrows_horz_0", "menu/art/arrows_horz_left", "menu/art/arrows_horz_right",
    ]

    /// The server address menu's pictures (`specifyserver_artlist`, `ui_specifyserver.c`).
    static let specifyServer = framesAndBack + ["menu/art/fight_0", "menu/art/fight_1"]

    /// The server browser's pictures (`ArenaServers_Cache`, `ui_servers2.c`).
    static let arenaServers = [
        "menu/art/back_0", "menu/art/back_1", "menu/art/create_0", "menu/art/create_1", "menu/art/specify_0",
        "menu/art/specify_1", "menu/art/refresh_0", "menu/art/refresh_1", "menu/art/fight_0", "menu/art/fight_1",
        "menu/art/arrows_vert_0", "menu/art/arrows_vert_top", "menu/art/arrows_vert_bot", "menu/art/unknownmap",
        "menu/art/pblogo",
    ]

    /// The server start menu's pictures (`StartServer_Cache`, `ui_startserver.c`).
    static let startServer = [
        "menu/art/back_0", "menu/art/back_1", "menu/art/next_0", "menu/art/next_1", "menu/art/frame2_l",
        "menu/art/frame1_r", "menu/art/maps_select", "menu/art/maps_selected", "menu/art/unknownmap",
        "menu/art/gs_arrows_0", "menu/art/gs_arrows_l", "menu/art/gs_arrows_r",
    ]

    /// The server options menu's pictures (`ServerOptions_Cache`, `ui_startserver.c`).
    static let serverOptions = [
        "menu/art/back_0", "menu/art/back_1", "menu/art/fight_0", "menu/art/fight_1", "menu/art/maps_select",
        "menu/art/unknownmap",
    ]

    /// The graphics options menu's pictures (`GraphicsOptions_Cache`, `ui_video.c`).
    static let graphicsOptions = framesAndBack + ["menu/art/accept_0", "menu/art/accept_1"]

    /// The five level-complete marks, one for each skill (`ART_MAP_COMPLETE1` to `5`).
    static let levelComplete = [
        "menu/art/level_complete1", "menu/art/level_complete2", "menu/art/level_complete3",
        "menu/art/level_complete4", "menu/art/level_complete5",
    ]

    /// The single-player level menu's pictures before its medals (`UI_SPLevelMenu_Cache`, `ui_splevel.c`).
    static let singlePlayerLevel =
        [
            "menu/art/maps_select", "menu/art/maps_selected", "menu/art/narrow_0", "menu/art/narrow_1",
            "menu/art/unknownmap",
        ]
        + levelComplete
        + [
            "menu/art/back_0", "menu/art/back_1", "menu/art/fight_0", "menu/art/fight_1", "menu/art/reset_0",
            "menu/art/reset_1", "menu/art/skirmish_0", "menu/art/skirmish_1",
        ]

    /// The pictures the level menu registers again after its medals, for the handles it keeps (`ui_splevel.c`).
    static let singlePlayerLevelHandles = ["menu/art/maps_selected", "menu/art/maps_select"] + levelComplete

    /// The skill menu's pictures (`UI_SPSkillMenu_Cache`, `ui_spskill.c`).
    static let singlePlayerSkill =
        ["menu/art/cut_frame", "menu/art/back_0.tga", "menu/art/back_1.tga", "menu/art/fight_0", "menu/art/fight_1"]
        + levelComplete

    /// The skill menu's two sounds: nightmare chosen, and silence (`ui_spskill.c`).
    static let singlePlayerSkillSounds = ["sound/misc/nightmare.wav", "sound/misc/silence.wav"]

    /// The postgame menu's pictures before its medals (`UI_SPPostgameMenu_Cache`, `ui_sppostgame.c`).
    static let singlePlayerPostgame = [
        "menu/art/menu_0", "menu/art/menu_1", "menu/art/replay_0", "menu/art/replay_1", "menu/art/next_0",
        "menu/art/next_1",
    ]

    /// The postgame sounds only the build scripts load (`ui_sppostgame.c`).
    static let singlePlayerPostgameScriptSounds = [
        "music/loss.wav", "music/win.wav", "sound/player/announce/youwin.wav",
    ]

    /// The six medals: accuracy, impressive, excellent, gauntlet, frags, victory (`ui_medalPicNames`,
    /// `ui_sppostgame.c`).
    static let medals = [
        "menu/medals/medal_accuracy", "menu/medals/medal_impressive", "menu/medals/medal_excellent",
        "menu/medals/medal_gauntlet", "menu/medals/medal_frags", "menu/medals/medal_victory",
    ]

    /// The six medals' sounds, in the order of ``medals`` (`ui_medalSounds`, `ui_sppostgame.c`).
    static let medalSounds = [
        "sound/feedback/accuracy.wav", "sound/feedback/impressive_a.wav", "sound/feedback/excellent_a.wav",
        "sound/feedback/gauntlet.wav", "sound/feedback/frags.wav", "sound/feedback/perfect.wav",
    ]

    /// The add-bots menu's pictures (`UI_AddBots_Cache`, `ui_addbots.c`).
    static let addBots = [
        "menu/art/back_0", "menu/art/back_1", "menu/art/accept_0", "menu/art/accept_1", "menu/art/addbotframe",
        "menu/art/arrows_vert_0", "menu/art/arrows_vert_top", "menu/art/arrows_vert_bot",
    ]

    /// The remove-bots menu's pictures (`UI_RemoveBots_Cache`, `ui_removebots.c`).
    static let removeBots = [
        "menu/art/addbotframe", "menu/art/back_0", "menu/art/back_1", "menu/art/delete_0", "menu/art/delete_1",
    ]

    /// The bot selection menu's pictures (`UI_BotSelectMenu_Cache`, `ui_startserver.c`).
    static let botSelect = [
        "menu/art/back_0", "menu/art/back_1", "menu/art/accept_0", "menu/art/accept_1", "menu/art/opponents_select",
        "menu/art/opponents_selected", "menu/art/gs_arrows_0", "menu/art/gs_arrows_l", "menu/art/gs_arrows_r",
    ]

    /// The CD-key menu's pictures (`UI_CDKeyMenu_Cache`, `ui_cdkey.c`).
    static let cdKey = [
        "menu/art/accept_0", "menu/art/accept_1", "menu/art/back_0", "menu/art/back_1", "menu/art/cut_frame",
    ]

    /// The mods menu's pictures (`UI_ModsMenu_Cache`, `ui_mods.c`).
    static let mods = [
        "menu/art/back_0", "menu/art/back_1", "menu/art/load_0", "menu/art/load_1", "menu/art/frame2_l",
        "menu/art/frame1_r",
    ]
}
