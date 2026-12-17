// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The functions menus and items point to, run by name (id's function pointers in `menuframework_s` and
/// `menucommon_s`).
///
/// Each chunk that ports a menu adds its cases to the enumerations in `MenuFunctions.swift` and switches over
/// them here. While an enumeration has no case its function can't be called, and its body is empty, since
/// Swift reports any code in it as never executed.
extension NativeUserInterface {
    /// Draws a menu that draws itself (a menu's `draw`).
    ///
    /// - Parameters:
    ///   - draw: The menu's drawing.
    ///   - menu: The menu.
    /// - Throws: `EngineError` when the drawing stops the level.
    mutating func drawMenu(_ draw: MenuDraw, _ menu: MenuIdentifier) throws(EngineError) {
        switch draw {
        case .main: try drawMainMenu()
        case .confirm: try drawConfirmMenu()
        case .message: try drawMessageMenu()
        case .credits: drawCredits()
        case .graphicsOptions: try drawGraphicsOptions()
        case .extendedGraphicsOptions: try drawExtendedGraphicsOptions()
        case .driverInformation: try drawDriverInformation()
        case .addBots: try drawAddBotsMenu()
        case .serverInformation: try drawServerInformation()
        case .arenaServers: try drawArenaServersMenu()
        case .singlePlayerLevel: try drawSinglePlayerLevelMenu()
        case .postgame: try drawPostgameMenu()
        case .reset: try drawResetMenu()
        }
    }

    /// Gives a key to a menu that takes its own keys (a menu's `key`).
    ///
    /// - Parameters:
    ///   - handler: The menu's key handling.
    ///   - menu: The menu.
    ///   - key: The key's number.
    ///   - sound: The sound to play, which the handler sets; 0 for none.
    /// - Throws: `EngineError` when the menu's work stops the level.
    mutating func menuKey(
        _ handler: MenuKey, _ menu: MenuIdentifier, key: Int32, sound: inout Int32
    ) throws(EngineError) {
        switch handler {
        case .errorMessage: sound = try errorMessageKey()
        case .confirm: sound = try confirmMenuKey(key)
        case .credits: sound = try creditsKey(key)
        case .playerSettings: sound = try playerSettingsKey(key)
        case .playerModel: sound = try playerModelKey(key)
        case .controls: sound = try controlsKey(key)
        case .teamOrders: sound = try teamOrdersKey(key)
        case .arenaServers: sound = try arenaServersKey(key)
        case .singlePlayerSkill: sound = try singlePlayerSkillKey(key)
        case .postgame: sound = try postgameKey(key)
        case .reset: sound = try resetMenuKey(key)
        }
    }

    /// Runs an item's callback (an item's `callback`).
    ///
    /// - Parameters:
    ///   - callback: The callback.
    ///   - menu: The item's menu.
    ///   - item: The item's place.
    ///   - event: What happened to it.
    /// - Throws: `EngineError` when the callback stops the level.
    mutating func runCallback(
        _ callback: MenuCallback, menu: MenuIdentifier, item: Int, event: MenuEvent
    ) throws(EngineError) {
        guard let identifier = self.item(menu, item)?.identifier else { return }
        switch callback {
        case .main: try mainMenuEvent(identifier, event: event)
        case .confirm: try confirmMenuEvent(identifier, event: event)
        case .cdKey: try cdKeyMenuEvent(identifier, event: event)
        case .setup: try setupMenuEvent(identifier, event: event)
        case .playerSettings: try playerSettingsEvent(identifier, event: event)
        case .mods: try modsMenuEvent(identifier, event: event)
        case .preferences: try preferencesEvent(item, event: event)
        case .graphicsOptions: try graphicsOptionsEvent(item, event: event)
        case .textureDetail: textureDetailEvent(event)
        case .applyGraphics: try applyGraphicsChanges(event)
        case .extendedGraphicsOptions: try extendedGraphicsEvent(item, event: event)
        case .applyExtendedGraphics: try applyExtendedGraphics(event)
        case .driverInformation: try driverInformationEvent(event)
        case .systemOptions: try systemOptionsEvent(menu, item, event: event)
        case .playerModel: try playerModelEvent(identifier, event: event)
        case .playerModelIcon: try playerModelIconEvent(identifier, event: event)
        case .controls: try controlsEvent(identifier, event: event)
        case .controlBinding: controlBindingEvent(identifier, event: event)
        case .inGame: try inGameMenuEvent(identifier, event: event)
        case .team: try teamMenuEvent(identifier, event: event)
        case .addBots: try addBotsMenuEvent(identifier, event: event)
        case .removeBots: try removeBotsMenuEvent(identifier, event: event)
        case .serverInformation: try serverInformationEvent(identifier, event: event)
        case .demos: try demosMenuEvent(identifier, event: event)
        case .cinematics: try cinematicsMenuEvent(identifier, event: event)
        case .teamOrdersList: try teamOrdersListEvent(event)
        case .teamOrdersBack: if event == .activated { try popMenu() }
        case .arenaServers: try arenaServersEvent(identifier, event: event)
        case .specifyServer: try specifyServerEvent(identifier, event: event)
        case .startServerMap: startServerMapEvent(identifier, event: event)
        case .startServerGameType: startServerGameTypeEvent(event)
        case .startServer: try startServerEvent(identifier, event: event)
        case .serverOptions: try serverOptionsEvent(identifier, event: event)
        case .serverOptionsPlayerName: try serverOptionsPlayerNameEvent(identifier, event: event)
        case .botSelectBot, .botSelectLeft, .botSelectRight, .botSelectBack, .botSelectAccept:
            try botSelectEvent(callback, identifier, event: event)
        case .singlePlayerLevel: try singlePlayerLevelEvent(identifier, event: event)
        case .singlePlayerSkill: try singlePlayerSkillEvent(identifier, event: event)
        case .postgame: try postgameEvent(identifier, event: event)
        case .reset: try resetMenuEvent(identifier, event: event)
        }
    }

    /// Draws a menu's status line for the item with the cursor (an item's `statusbar`).
    ///
    /// - Parameters:
    ///   - statusBar: The status line's drawing.
    ///   - menu: The menu.
    ///   - item: The item's place.
    /// - Throws: `EngineError` when the drawing stops the level.
    mutating func drawStatusBar(_ statusBar: MenuStatusBar, menu: MenuIdentifier, item: Int) throws(EngineError) {
        switch statusBar {
        case .controls: drawControlsStatusBar()
        case .serverOptions: drawServerOptionsStatusBar()
        }
    }

    /// Draws an item that its menu draws (an item's `ownerdraw`).
    ///
    /// - Parameters:
    ///   - ownerDraw: The drawing.
    ///   - menu: The menu.
    ///   - item: The item's place.
    /// - Throws: `EngineError` when the drawing stops the level.
    mutating func drawOwnerItem(_ ownerDraw: MenuOwnerDraw, menu: MenuIdentifier, item: Int) throws(EngineError) {
        guard let target = self.item(menu, item) else { return }
        let hasFocus = menus[menu]?.cursor == item
        switch ownerDraw {
        case .cdKey: drawCDKey(target, hasFocus: hasFocus)
        case .playerName: drawPlayerName(target, hasFocus: hasFocus)
        case .handicap: drawHandicap(target, hasFocus: hasFocus)
        case .effects: drawEffects(target, hasFocus: hasFocus)
        case .player: try drawPlayerSettingsModel(target)
        case .crosshair: drawCrosshair(target, hasFocus: hasFocus)
        case .playerModel: try drawPlayerModelChoice(target)
        case .controlsPlayer: try drawControlsPlayer(target)
        case .keyBinding: drawKeyBinding(target, hasFocus: hasFocus)
        case .teamOrdersList: drawOrdersList(target, hasFocus: hasFocus)
        case .startServerLevelshot: drawStartServerLevelshot(at: item)
        case .serverOptionsLevelshot: drawServerOptionsLevelshot(at: item)
        case .serverOptionsPlayerName: drawServerOptionsPlayerName(target, hasFocus: hasFocus)
        }
    }
}
