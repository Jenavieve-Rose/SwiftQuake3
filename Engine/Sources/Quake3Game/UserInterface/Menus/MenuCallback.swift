// SPDX-License-Identifier: GPL-2.0-or-later

/// A function a menu item calls when it gains or loses the cursor or is chosen (an item's `callback` pointer).
///
/// ``NativeUserInterface/runCallback(_:menu:item:event:)`` runs it.
enum MenuCallback: Sendable {
    /// The main menu's items (`Main_MenuEvent`, `ui_menu.c`).
    case main

    /// The answers of a question (`ConfirmMenu_Event`, `ui_confirm.c`).
    case confirm

    /// The CD-key menu's buttons (`UI_CDKeyMenu_Event`, `ui_cdkey.c`).
    case cdKey

    /// The setup menu's items (`UI_SetupMenu_Event`, `ui_setup.c`).
    case setup

    /// The player settings' buttons (`PlayerSettings_MenuEvent`, `ui_playersettings.c`).
    case playerSettings

    /// The mods menu's list and buttons (`UI_Mods_MenuEvent`, `ui_mods.c`).
    case mods

    /// The game options (`Preferences_Event`, `ui_preferences.c`).
    case preferences

    /// The graphics options' tabs, preset, mode, driver information and back (`GraphicsOptions_Event`,
    /// `ui_video.c`).
    case graphicsOptions

    /// The texture detail slider (`GraphicsOptions_TQEvent`, `ui_video.c`).
    case textureDetail

    /// The port's graphics options: tabs, preset, V-Sync, Max FPS, texture detail and back (D-24).
    case extendedGraphicsOptions

    /// The port's graphics options' accept button (D-24).
    case applyExtendedGraphics

    /// The graphics options' accept button (`GraphicsOptions_ApplyChanges`, `ui_video.c`).
    case applyGraphics

    /// The driver information's back button (`DriverInfo_Event`, `ui_video.c`).
    case driverInformation

    /// The display, sound and network options (`UI_DisplayOptionsMenu_Event`, `UI_SoundOptionsMenu_Event`,
    /// `UI_NetworkOptionsMenu_Event`).
    case systemOptions

    /// The player model menu's arrows and back button (`PlayerModel_MenuEvent`, `ui_playermodel.c`).
    case playerModel

    /// The player model menu's icons (`PlayerModel_PicEvent`, `ui_playermodel.c`).
    case playerModelIcon

    /// The controls' tabs, back button, switches and sliders (`Controls_MenuEvent`, `ui_controls2.c`).
    case controls

    /// The controls' key bindings (`Controls_ActionEvent`, `ui_controls2.c`).
    case controlBinding

    /// The in-game menu's items (`InGame_Event`, `ui_ingame.c`).
    case inGame

    /// The team choices (`TeamMain_MenuEvent`, `ui_team.c`).
    case team

    /// The add-bots menu's names, arrows and buttons (`UI_AddBotsMenu_*Event`, `ui_addbots.c`).
    case addBots

    /// The remove-bots menu's names, arrows and buttons (`UI_RemoveBotsMenu_*Event`, `ui_removebots.c`).
    case removeBots

    /// The server information's buttons (`ServerInfo_Event`, `ui_serverinfo.c`).
    case serverInformation

    /// The demos menu's list, arrows and buttons (`Demos_MenuEvent`, `ui_demo2.c`).
    case demos

    /// The films and the back button (`UI_CinematicsMenu_Event` and `UI_CinematicsMenu_BackEvent`,
    /// `ui_cinematics.c`).
    case cinematics

    /// The team orders' list (`UI_TeamOrdersMenu_ListEvent`, `ui_teamorders.c`).
    case teamOrdersList

    /// The team orders' back button (`UI_TeamOrdersMenu_BackEvent`, `ui_teamorders.c`).
    case teamOrdersBack

    /// The server browser's controls (`ArenaServers_Event`, `ui_servers2.c`).
    case arenaServers

    /// The specify-server menu's buttons (`SpecifyServer_Event`, `ui_specifyserver.c`).
    case specifyServer

    /// The start-server menu's map buttons (`StartServer_MapEvent`, `ui_startserver.c`).
    case startServerMap

    /// The start-server menu's game type (`StartServer_GametypeEvent`, `ui_startserver.c`).
    case startServerGameType

    /// The start-server menu's arrows and buttons (`StartServer_MenuEvent`, `ui_startserver.c`).
    case startServer

    /// The server options' slot types, dedicated choice and buttons (`ServerOptions_Event`, `ui_startserver.c`).
    case serverOptions

    /// The server options' slot names (`ServerOptions_PlayerNameEvent`, `ui_startserver.c`).
    case serverOptionsPlayerName

    /// The bot select menu's bots (`UI_BotSelectMenu_BotEvent`, `ui_startserver.c`).
    case botSelectBot

    /// The bot select menu's left arrow (`UI_BotSelectMenu_LeftEvent`, `ui_startserver.c`).
    case botSelectLeft

    /// The bot select menu's right arrow (`UI_BotSelectMenu_RightEvent`, `ui_startserver.c`).
    case botSelectRight

    /// The bot select menu's back button (`UI_BotSelectMenu_BackEvent`, `ui_startserver.c`).
    case botSelectBack

    /// The bot select menu's accept button (`UI_BotSelectMenu_SelectEvent`, `ui_startserver.c`).
    case botSelectAccept

    /// The single-player level menu's arrows, maps, player, medals and buttons (the events of `ui_splevel.c`).
    case singlePlayerLevel

    /// The difficulty menu's skills and buttons (the events of `ui_spskill.c`).
    case singlePlayerSkill

    /// The single-player results' buttons (the events of `ui_sppostgame.c`).
    case postgame

    /// The reset question's answers (`Reset_MenuEvent`, `ui_spreset.c`).
    case reset
}
