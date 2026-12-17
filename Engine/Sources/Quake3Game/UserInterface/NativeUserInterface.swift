// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The `q3_ui` module ported to Swift: the menus of Quake III Arena 1.32b (`code/q3_ui`, as `ui.q3asm` builds
/// `ui.qvm`; the rankings' menus are not in it and are not ported).
///
/// The client makes one each time it would load the bytecode, so what id keeps in globals starts afresh with
/// it. It reaches the client only through ``services`` (id's `trap_*` calls), and the client reaches it only
/// through ``UserInterfaceModule`` (design doc D-5). The retail bytecode is the oracle: given the same answers,
/// this module makes the same calls on the renderer and the sound system, in the same order (test T13.8).
///
/// The properties are id's `uis` (``realTime``, the cursor, the menu stack, the scale), the media of
/// `Menu_Cache`, the arenas and bots of `ui_gameinfo.c` and the player model's clock of `ui_players.c`. The
/// menus live in ``menus`` under their ``MenuIdentifier``, each built afresh when it opens, with what a menu keeps
/// besides its items in a state of its own, such as ``levelMenu``.
///
/// id's module is built without `NDEBUG`, so its debugging code is part of the retail bytecode and is ported:
/// F11 draws the items' bounds and the cursor's place, F12 takes a screenshot, and unknown menus are reported.
///
/// ```swift
/// var ui = NativeUserInterface(services: services)
/// try ui.initialise(isConnecting: false)
/// try ui.setActiveMenu(0)
/// ```
public struct NativeUserInterface: ~Copyable {
    /// The client's answers to the module's calls.
    let services: any UserInterfaceServices

    /// The copies of the module's console variables, in ``UserInterfaceSetting`` order.
    var settings = [GameVariable](repeating: GameVariable(handle: 0), count: UserInterfaceSetting.allCases.count)

    /// The milliseconds between the last two refreshes (`uis.frametime`).
    var frameTime: Int32 = 0

    /// The client's real time at the last refresh (`uis.realtime`).
    var realTime: Int32 = 0

    /// The mouse cursor's place across, from 0 to 640 (`uis.cursorx`).
    var cursorX: Int32 = 0

    /// The mouse cursor's place down, from 0 to 480 (`uis.cursory`).
    var cursorY: Int32 = 0

    /// The open menus, the bottom first (`uis.stack` and `uis.menusp`).
    var stack: [MenuIdentifier] = []

    /// The menu that is drawn and takes input, or `nil` (`uis.activemenu`).
    var activeMenu: MenuIdentifier?

    /// The menus that have been built, by name.
    var menus: [MenuIdentifier: MenuFramework] = [:]

    /// What the renderer can do and its window's size, read at start-up (`uis.glconfig`).
    var graphics = GraphicsConfiguration()

    /// A Boolean value that indicates whether the items' bounds and the cursor's place are drawn; F11 switches it
    /// (`uis.debug`).
    var isDebugging = false

    /// The media every menu uses.
    var media = UserInterfaceMedia()

    /// The pixels of the window to one unit of the 640 by 480 layout (`uis.scale`).
    var scale: Float = 0

    /// The pixels left at each side of a window wider than 4:3 (`uis.bias`).
    var bias: Float = 0

    /// A Boolean value that indicates whether the game's data is the demo's (`uis.demoversion`).
    var isDemoVersion = false

    /// A Boolean value that indicates whether the active menu has not been drawn since it opened
    /// (`uis.firstdraw`).
    var isFirstDraw = false

    /// A Boolean value that indicates whether the next refresh plays the sound of a menu opening
    /// (`m_entersound`).
    var playsEnterSound = false

    /// The arenas and bots, and how many arenas single player has (`ui_gameinfo.c`).
    var gameInformation = GameInformation()

    /// The time the player model is drawn at (`dp_realtime`, `ui_players.c`).
    var playerTime: Int32 = 0

    /// How high the player model is in its jump, in the layout's units (`jumpHeight`, `ui_players.c`).
    var jumpHeight: Float = 0

    /// A Boolean value that indicates whether the single-player level menu is rebuilt when it next draws
    /// (`levelMenuInfo.reinit`, `ui_splevel.c`); `iamacheater` sets it.
    var isLevelMenuReinitialised = false

    /// The module's `rand`, which starts from 0 at each load as the one in `bg_lib.c` does.
    var random = GameRandom(seed: 0)

    /// The main menu's banner and error (`s_main` and `s_errorMessage`, `ui_menu.c`).
    var mainMenuState = MainMenuState()

    /// The open question or message (`s_confirm`, `ui_confirm.c`).
    var confirm = ConfirmState()

    /// The player settings menu's pictures and model (`s_playersettings`, `ui_playersettings.c`).
    var playerSettings = PlayerSettingsState()

    /// The mods menu's folders (`s_mods`, `ui_mods.c`).
    var mods = ModsState()

    /// The ten crosshairs of the game options, none first (`crosshairShader`, `ui_preferences.c`).
    var preferencesCrosshairs: [Int32] = []

    /// The graphics choices the graphics options opened with (`s_ivo`, `ui_video.c`).
    var initialVideo = VideoOptions()

    /// The choices the port's graphics page opened with, when `ui_extendedOptions` shows it (D-24).
    var initialGraphics = GraphicsChoices()

    /// The renderer's extensions as the driver information lists them (`s_driverinfo.strings`, `ui_video.c`).
    var driverExtensions: [String] = []

    /// The player model menu's models and choice (`s_playermodel`, `ui_playermodel.c`).
    var playerModels = PlayerModelMenuState()

    /// The controls menu's bindings and state (`s_controls` and `g_bindings`, `ui_controls2.c`).
    var controls = ControlsState()

    /// The add-bots menu's list (`addBotsMenuInfo`, `ui_addbots.c`).
    var addBots = BotListState()

    /// The remove-bots menu's list (`removeBotsMenuInfo`, `ui_removebots.c`).
    var removeBots = BotListState()

    /// The server information menu's text (`s_serverinfo`, `ui_serverinfo.c`).
    var serverInformation = ServerInformationState()

    /// The team orders menu's bots and game type (`teamOrdersMenuInfo`, `ui_teamorders.c`).
    var teamOrders = TeamOrdersState()

    /// The server browser's lists and choices, kept from one opening to the next.
    ///
    /// The static lists and choices of `ui_servers2.c`.
    var serverLists = ServerLists()

    /// The server browser's pings, lines and favourites (`g_arenaservers`, `ui_servers2.c`).
    var arenaServers = ArenaServersState()

    /// The start-server menu's maps (`s_startserver`, `ui_startserver.c`).
    var startServer = StartServerState()

    /// The server options menu's slots and places (`s_serveroptions`, `ui_startserver.c`).
    var serverOptions = ServerOptionsState()

    /// The bot select menu's bots (`botSelectInfo`, `ui_startserver.c`).
    var botSelect = BotSelectState()

    /// The single-player level menu's tiers and choice, kept between openings (the statics of `ui_splevel.c`).
    var levelTiers = LevelMenuTiers()

    /// The single-player level menu's levels, medals and opponents (`levelMenuInfo`, `ui_splevel.c`).
    var levelMenu = LevelMenuState()

    /// The difficulty menu's level, marks and sounds (`skillMenuInfo`, `ui_spskill.c`).
    var skillMenu = SkillMenuState()

    /// The single-player results (`postgameMenuInfo`, `ui_sppostgame.c`).
    var postgame = PostgameState()

    /// The left of the slash between the reset question's answers (`s_reset.slashX`, `ui_spreset.c`).
    var resetSlashX: Int32 = 0

    /// The width of the layout every menu is drawn in (`SCREEN_WIDTH`).
    static let screenWidth: Int32 = 640

    /// The height of the layout (`SCREEN_HEIGHT`).
    static let screenHeight: Int32 = 480

    /// The most menus open at once (`MAX_MENUDEPTH`).
    static let maximumMenuDepth = 8

    /// The input bit of the user interface (`KEYCATCH_UI`).
    static let userInterfaceCatcher: Int32 = 0x0002

    /// The sound channel menus play on (`CHAN_LOCAL_SOUND`).
    static let localSoundChannel: Int32 = 6

    /// The sound channel the player model's weapon change plays on (`CHAN_LOCAL`).
    static let localChannel: Int32 = 1

    /// Creates a module that calls the client through `services`.
    ///
    /// - Parameter services: The client's answers.
    public init(services: any UserInterfaceServices) {
        self.services = services
    }

    /// Returns the module's copy of a console variable.
    ///
    /// - Parameter setting: The variable.
    /// - Returns: The copy, as of the last update.
    func variable(_ setting: UserInterfaceSetting) -> GameVariable { settings[setting.rawValue] }

    /// Prints text on the console after formatting it as the bytecode's `vsprintf` does (`Com_Printf`).
    ///
    /// - Parameters:
    ///   - format: The format, in C's `printf` style.
    ///   - arguments: The values for the format's conversions.
    func print(_ format: String, _ arguments: QVMArgument...) {
        services.print(QVMFormat.format(format, arguments: arguments))
    }

    /// Returns the error that stops the level, as `trap_Error` raises it.
    ///
    /// - Parameter text: The message.
    /// - Returns: The error, which the caller throws.
    func error(_ text: String) -> EngineError { .drop(text) }
}
