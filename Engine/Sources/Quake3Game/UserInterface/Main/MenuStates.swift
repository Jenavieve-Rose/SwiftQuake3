// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// What the main menu keeps between frames besides its items (`mainmenu_t` and `errorMessage_t`, `ui_menu.c`).
///
/// ```swift
/// mainMenuState.errorMessage = variableText("com_errorMessage")
/// ```
struct MainMenuState {
    /// The banner model drawn across the top (`bannerModel`).
    var bannerModel: Int32 = 0

    /// The error of the last drop, shown in place of the items when not empty (`errorMessage`).
    var errorMessage = ""
}

/// What a yes-or-no question or a message keeps besides its items (`confirmMenu_t`, `ui_confirm.c`).
///
/// ```swift
/// confirm = ConfirmState(question: "EXIT GAME?", style: [.centre, .inverse], action: .exitGame)
/// ```
struct ConfirmState {
    /// The question (`question`).
    var question = ""

    /// How the question or the message's lines are drawn (`style`).
    var style: TextStyle = []

    /// Where the slash between YES and NO is drawn across (`slashX`).
    var slashX: Int32 = 0

    /// What the answer does, or `nil` for nothing (`action`).
    var action: ConfirmAction?

    /// What is drawn below the question, or `nil` for nothing (`draw`).
    var drawing: ConfirmDrawing?

    /// A message's lines (`lines`).
    var lines: [String] = []
}

/// What a question does with its answer (the `action` functions passed to `UI_ConfirmMenu`).
enum ConfirmAction: Sendable {
    /// No quits the game (`NeedCDAction` and `NeedCDKeyAction`, `ui_atoms.c`).
    case quitIfRefused

    /// Yes closes the main menu and shows the credits (`MainMenu_ExitAction`, `ui_menu.c`).
    case exitGame

    /// Yes runs the default configuration and restarts the variables and the renderer
    /// (`Setup_ResetDefaults_Action`, `ui_setup.c`).
    case resetDefaults

    /// Yes closes the question and restarts the level at once (`InGame_RestartAction`, `ui_ingame.c`).
    case restartArena

    /// Yes turns PunkBuster on; either answer sets the browser's spin control back to `cl_punkbuster`
    /// (`Punkbuster_ConfirmEnable`, `ui_servers2.c`).
    case enablePunkBuster

    /// Yes turns PunkBuster off and says so; either answer sets the browser's spin control back to
    /// `cl_punkbuster` (`Punkbuster_ConfirmDisable`, `ui_servers2.c`).
    case disablePunkBuster

    /// Yes clears the single-player progress and opens the level menu again (`UI_SPLevelMenu_ResetAction`,
    /// `ui_splevel.c`).
    case resetGame
}

/// What a question draws below itself (the `draw` functions passed to `UI_ConfirmMenu`).
enum ConfirmDrawing: Sendable {
    /// The warning that every option goes back to its default (`Setup_ResetDefaults_Draw`, `ui_setup.c`).
    case resetDefaultsWarning

    /// The warning that the single-player progress is cleared (`UI_SPLevelMenu_ResetDraw`, `ui_splevel.c`).
    case resetGameWarning
}

/// What the player settings menu keeps besides its items (`playersettings_t`, `ui_playersettings.c`).
///
/// ```swift
/// try setPlayerModel(&playerSettings.player, to: "sarge")
/// ```
struct PlayerSettingsState {
    /// The bar under the effect colours (`fxBasePic`).
    var effectsBase: Int32 = 0

    /// The seven effect colours (`fxPic`).
    var effects: [Int32] = []

    /// The model drawn (`playerinfo`).
    var player = PlayerModel()

    /// The model variable the drawn model was loaded from (`playerModel`).
    var modelName = ""
}

/// The mods the mods menu lists (`mods_t`, `ui_mods.c`).
///
/// The list item holds the descriptions; this holds each one's folder.
struct ModsState {
    /// Each listed mod's folder, the base game's empty (`fs_gameList`).
    var folders: [String] = []
}

/// The player model menu's models, page and choice (`s_playermodel`, `ui_playermodel.c`).
///
/// Opening the menu clears everything but the three names, which id keeps in static buffers that outlive it.
///
/// ```swift
/// playerModels = PlayerModelMenuState(keepingNamesOf: playerModels)
/// ```
struct PlayerModelMenuState {
    /// Every model's icon, `models/players/<model>/icon_<skin>` (`modelnames`).
    var icons: [String] = []

    /// The page of sixteen icons showing (`modelpage`).
    var page: Int32 = 0

    /// How many pages the icons fill (`numpages`).
    var pageCount: Int32 = 0

    /// The chosen model and skin, `<model>/<skin>` (`modelskin`).
    var modelSkin = ""

    /// The chosen icon's number (`selectedmodel`).
    var selected: Int32 = 0

    /// The chosen model, as drawn (`playerinfo`).
    var player = PlayerModel()

    /// The player's name, cleaned, at the bottom (`playername`).
    var playerName = ""

    /// The chosen model's name in capitals, at the top (`modelname`).
    var modelName = ""

    /// The chosen skin's name in capitals, under the model (`skinname`).
    var skinName = ""

    /// Creates the state of a freshly opened menu.
    ///
    /// - Parameter previous: The state before, whose three names carry over.
    init(keepingNamesOf previous: PlayerModelMenuState) {
        playerName = previous.playerName
        modelName = previous.modelName
        skinName = previous.skinName
    }

    /// Creates an empty state.
    init() {}
}
