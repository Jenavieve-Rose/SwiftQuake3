// SPDX-License-Identifier: GPL-2.0-or-later

/// A menu of `q3_ui`, as ``NativeUserInterface/menus`` and the menu stack name it.
///
/// Each case is one of id's static `menuframework_s` structures, from the file in its comment. Chunks 13.7b to
/// 13.7e port their files; a menu that a ported one opens before its own chunk has a case and a stub.
///
/// ```swift
/// try pushMenu(.setup)
/// ```
enum MenuIdentifier: Hashable, Sendable {
    /// The main menu (`s_main`, `ui_menu.c`).
    case main

    /// The error shown in place of the main menu after a drop (`s_errorMessage`, `ui_menu.c`).
    case errorMessage

    /// The menu over a game in progress (`s_ingame`, `ui_ingame.c`).
    case inGame

    /// A yes-or-no question or a message (`s_confirm`, `ui_confirm.c`).
    case confirm

    /// The CD key's entry (`cdkeyMenuInfo`, `ui_cdkey.c`).
    case cdKey

    /// The credits shown when the game quits (`s_credits`, `ui_credits.c`).
    case credits

    /// The setup menu (`setupMenuInfo`, `ui_setup.c`).
    case setup

    /// The player's name, handicap, effects colour and model (`s_playersettings`, `ui_playersettings.c`).
    case playerSettings

    /// The mods to load (`s_mods`, `ui_mods.c`).
    case mods

    /// The game options (`s_preferences`, `ui_preferences.c`).
    case preferences

    /// The single-player level choice (`levelMenuInfo`, `ui_splevel.c`).
    case singlePlayerLevel

    /// The single-player results (`postgameMenuInfo`, `ui_sppostgame.c`).
    case singlePlayerPostgame

    /// The difficulty of a single-player level (`skillMenuInfo`, `ui_spskill.c`).
    case singlePlayerSkill

    /// The question that clears the single-player progress (`s_reset`, `ui_spreset.c`).
    case reset

    /// The cinematics (`cinematicsMenuInfo`, `ui_cinematics.c`).
    case cinematics

    /// The team orders (`teamOrdersMenuInfo`, `ui_teamorders.c`).
    case teamOrders

    /// The graphics options (`s_graphicsoptions`, `ui_video.c`).
    case graphicsOptions

    /// The port's graphics options, shown in place of id's when `ui_extendedOptions` is 1 (D-24).
    case extendedGraphicsOptions

    /// The driver information (`s_driverinfo`, `ui_video.c`).
    case driverInformation

    /// The display options (`displayOptionsInfo`, `ui_display.c`).
    case displayOptions

    /// The sound options (`soundOptionsInfo`, `ui_sound.c`).
    case soundOptions

    /// The network options (`networkOptionsInfo`, `ui_network.c`).
    case networkOptions

    /// The player model menu (`s_playermodel`, `ui_playermodel.c`).
    case playerModel

    /// The controls (`s_controls`, `ui_controls2.c`).
    case controls

    /// The team choice of the in-game menu (`s_teammain`, `ui_team.c`).
    case team

    /// The bots to add (`addBotsMenuInfo`, `ui_addbots.c`).
    case addBots

    /// The bots to remove (`removeBotsMenuInfo`, `ui_removebots.c`).
    case removeBots

    /// The server's information (`s_serverinfo`, `ui_serverinfo.c`).
    case serverInformation

    /// The demos (`s_demos`, `ui_demo2.c`).
    case demos

    /// The server browser (`g_arenaservers`, `ui_servers2.c`).
    case arenaServers

    /// The menu that connects to an address typed in (`s_specifyserver`, `ui_specifyserver.c`).
    case specifyServer

    /// The choice of a new server's map and game type (`s_startserver`, `ui_startserver.c`).
    case startServer

    /// The new server's options (`s_serveroptions`, `ui_startserver.c`).
    case serverOptions

    /// The choice of a bot for a slot of the server options (`botSelectInfo`, `ui_startserver.c`).
    case botSelect
}

/// A function that draws a whole menu in place of the framework's drawing (a menu's `draw` pointer).
///
/// ``NativeUserInterface/drawMenu(_:_:)`` runs it.
enum MenuDraw: Sendable {
    /// The banner, the items or the error, and the copyright (`Main_MenuDraw`, `ui_menu.c`).
    case main

    /// The frame, the question and the slash between the answers (`ConfirmMenu_Draw`, `ui_confirm.c`).
    case confirm

    /// The frame and the lines of a message (`MessageMenu_Draw`, `ui_confirm.c`).
    case message

    /// The credits (`UI_CreditMenu_Draw`, `ui_credits.c`).
    case credits

    /// The graphics options, fixed up first (`GraphicsOptions_MenuDraw`, `ui_video.c`).
    case graphicsOptions

    /// The port's graphics options, fixed up first as id's are (D-24).
    case extendedGraphicsOptions

    /// The driver information (`DriverInfo_MenuDraw`, `ui_video.c`).
    case driverInformation

    /// The banner and frame of the bots to add (`UI_AddBotsMenu_Draw`, `ui_addbots.c`).
    case addBots

    /// The server's keys and values (`ServerInfo_MenuDraw`, `ui_serverinfo.c`).
    case serverInformation

    /// The server browser, which pings before it draws (`ArenaServers_MenuDraw`, `ui_servers2.c`).
    case arenaServers

    /// The single-player level menu, with its medals, levels and opponents (`UI_SPLevelMenu_MenuDraw`,
    /// `ui_splevel.c`).
    case singlePlayerLevel

    /// The single-player results in their phases (`UI_SPPostgameMenu_MenuDraw`, `ui_sppostgame.c`).
    case postgame

    /// The reset question and its warning (`Reset_MenuDraw`, `ui_spreset.c`).
    case reset
}

/// A function that takes a menu's keys in place of the framework's handling (a menu's `key` pointer).
///
/// ``NativeUserInterface/menuKey(_:_:key:sound:)`` runs it.
enum MenuKey: Sendable {
    /// Any key leaves the error for the main menu (`ErrorMessage_Key`, `ui_menu.c`).
    case errorMessage

    /// Y and N answer, and the arrows move between the answers (`ConfirmMenu_Key`, `ui_confirm.c`).
    case confirm

    /// A key, not a character, quits (`UI_CreditMenu_Key`, `ui_credits.c`).
    case credits

    /// Leaving saves the settings (`PlayerSettings_MenuKey`, `ui_playersettings.c`).
    case playerSettings

    /// The player model menu, whose arrows move along the icons (`PlayerModel_MenuKey`, `ui_playermodel.c`).
    case playerModel

    /// The controls, which bind the key pressed while waiting (`Controls_MenuKey`, `ui_controls2.c`).
    case controls

    /// The team orders, whose list takes clicks and the arrows itself (`UI_TeamOrdersMenu_Key`,
    /// `ui_teamorders.c`).
    case teamOrders

    /// The server browser, which stops a refresh on the space bar and removes a favourite on Delete
    /// (`ArenaServers_MenuKey`, `ui_servers2.c`).
    case arenaServers

    /// The difficulty menu, which stops the announcement on leaving (`UI_SPSkillMenu_Key`, `ui_spskill.c`).
    case singlePlayerSkill

    /// The single-player results, whose keys skip the phases first (`UI_SPPostgameMenu_MenuKey`,
    /// `ui_sppostgame.c`).
    case postgame

    /// The reset question, which answers on Y and N (`Reset_MenuKey`, `ui_spreset.c`).
    case reset
}

/// A function that draws a menu's status line while an item has the cursor (an item's `statusbar` pointer).
///
/// Each chunk adds its cases and handles them in ``NativeUserInterface/drawStatusBar(_:menu:item:)``.
enum MenuStatusBar: Sendable {
    /// The help under the controls' switches and sliders (`Controls_StatusBar`, `ui_controls2.c`).
    case controls

    /// The hint under the server options' limits (`ServerOptions_StatusBar`, `ui_startserver.c`).
    case serverOptions
}

/// A function that draws an item in place of its type's drawing (an item's `ownerdraw` pointer).
///
/// ``NativeUserInterface/drawOwnerItem(_:menu:item:)`` runs it.
enum MenuOwnerDraw: Sendable {
    /// The CD key's field and what the key looks like (`UI_CDKeyMenu_DrawKey`, `ui_cdkey.c`).
    case cdKey

    /// The player's name (`PlayerSettings_DrawName`, `ui_playersettings.c`).
    case playerName

    /// The handicap (`PlayerSettings_DrawHandicap`, `ui_playersettings.c`).
    case handicap

    /// The effects colour (`PlayerSettings_DrawEffects`, `ui_playersettings.c`).
    case effects

    /// The player model (`PlayerSettings_DrawPlayer`, `ui_playersettings.c`).
    case player

    /// The crosshair option (`Crosshair_Draw`, `ui_preferences.c`).
    case crosshair

    /// The model chosen in the player model menu (`PlayerModel_DrawPlayer`, `ui_playermodel.c`).
    case playerModel

    /// The controls' model (`Controls_DrawPlayer`, `ui_controls2.c`).
    case controlsPlayer

    /// A key binding of the controls (`Controls_DrawKeyBinding`, `ui_controls2.c`).
    case keyBinding

    /// The team orders' list (`UI_TeamOrdersMenu_ListDraw`, `ui_teamorders.c`).
    case teamOrdersList

    /// A start-server map's level shot and name (`StartServer_LevelshotDraw`, `ui_startserver.c`).
    case startServerLevelshot

    /// The server options' level shot, map and game type (`ServerOptions_LevelshotDraw`, `ui_startserver.c`).
    case serverOptionsLevelshot

    /// A server options slot's name (`PlayerName_Draw`, `ui_startserver.c`).
    case serverOptionsPlayerName
}
