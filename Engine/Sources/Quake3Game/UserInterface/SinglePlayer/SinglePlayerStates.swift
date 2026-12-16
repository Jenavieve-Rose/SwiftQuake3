// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The tiers the single-player level menu moves between and the level chosen, kept from one opening of the
/// menu to the next (the statics of `ui_splevel.c`).
///
/// ``NativeUserInterface/singlePlayerLevelMenu()`` works out the bounds and the player's progress each time it
/// opens; the chosen tier and level come from `ui_spSelection` when it is set. A tier holds four levels; the
/// training level is tier -1 when it exists, and the final level a tier of its own after the last.
///
/// ```swift
/// let level = levelTiers.selectedSet * GameInformation.arenasPerTier + levelTiers.selectedArena
/// ```
struct LevelMenuTiers {
    /// The tier shown (`selectedArenaSet`).
    var selectedSet: Int32 = 0

    /// The level chosen within the tier, 0 to 3, or -1 when the tier is locked (`selectedArena`).
    var selectedArena: Int32 = 0

    /// The tier of the first level not won (`currentSet`).
    var currentSet: Int32 = 0

    /// The first level not won within ``currentSet`` (`currentGame`).
    var currentGame: Int32 = 0

    /// The training tier, always -1 (`trainingTier`).
    var trainingTier: Int32 = -1

    /// The final tier: the number of ordinary tiers (`finalTier`).
    var finalTier: Int32 = 0

    /// The first tier the left arrow reaches (`minTier`).
    var minimumTier: Int32 = 0

    /// The last tier the right arrow reaches (`maxTier`).
    var maximumTier: Int32 = 0
}

/// What the single-player level menu keeps besides its items, cleared each time it opens (`levelMenuInfo_t`,
/// `ui_splevel.c`).
///
/// The menu's four map pictures name the pictures in ``pictureNames``, and the player's picture
/// ``playerPicture``; ``NativeUserInterface/setLevelMenuItems()`` fills the rest from the tier shown.
///
/// ```swift
/// let name = levelMenu.levelNames[Int(levelTiers.selectedArena)]
/// ```
struct LevelMenuState {
    /// The info of the level chosen, or `nil` before one is (`selectedArenaInfo`).
    var selectedArena: InfoString?

    /// The number of levels the tier shows: 4, or 1 for training and the final (`numMaps`).
    var mapCount = 0

    /// Each map picture's name: its level shot, the unknown map, or empty (`levelPicNames`).
    var pictureNames = [String](repeating: "", count: 4)

    /// Each level's map, in capitals and cut to 15 bytes (`levelNames`).
    var levelNames = [String](repeating: "", count: 4)

    /// Each level's best finish, 0 for none and at most 8 (`levelScores`).
    var scores = [Int32](repeating: 0, count: 4)

    /// The skill of each level's best finish, 1 to 5 (`levelScoresSkill`).
    var scoreSkills = [Int32](repeating: 0, count: 4)

    /// The frame round the chosen level (`levelSelectedPic`).
    var selectedPicture: Int32 = 0

    /// The frame round the level with the cursor (`levelFocusPic`).
    var focusPicture: Int32 = 0

    /// The marks of a level won at each skill, 1 to 5 (`levelCompletePic`).
    var completePictures = [Int32](repeating: 0, count: 5)

    /// The model variable the player's picture was made from (`playerModel`).
    var playerModel = ""

    /// The player's icon (`playerPicName`).
    var playerPicture = ""

    /// The count of each of the six medals, the frags rounded down to hundreds (`awardLevels`).
    var awardLevels = [Int32](repeating: 0, count: 6)

    /// Each medal's sound, played when its picture is clicked (`awardSounds`).
    var awardSounds = [Int32](repeating: 0, count: 6)

    /// The number of medals shown, which places the buttons after them among the items.
    var awardCount = 0

    /// The opponents of the level chosen, at most seven: each one's icon, 0 for none, and name cut to 9 bytes
    /// (`botPics`, `botNames` and `numBots`).
    var bots: [(picture: Int32, name: String)] = []
}

/// What the difficulty menu keeps besides its items (`skillMenuInfo_t`, `ui_spskill.c`).
///
/// The level menu opens it with the level to play, which FIGHT starts.
///
/// ```swift
/// try singlePlayerSkillMenu(levelMenu.selectedArena)
/// ```
struct SkillMenuState {
    /// The info of the level to play (`arenaInfo`).
    var arena: InfoString?

    /// The mark of each skill, 1 to 5, shown under the choices (`skillpics`).
    var skillPictures = [Int32](repeating: 0, count: 5)

    /// The announcement played on choosing the NIGHTMARE skill (`nightmareSound`).
    var nightmareSound: Int32 = 0

    /// The silence that stops it (`silenceSound`).
    var silenceSound: Int32 = 0
}

/// What the single-player results keep besides their items, cleared each time they open
/// (`postgameMenuInfo_t`, `ui_sppostgame.c`).
///
/// The `postgame` command fills them from the game's results. The results then show in three phases: the
/// podium with the winner's announcement, the medals one by one, and the medals with the buttons.
///
/// ```swift
/// if postgame.phase == 3 { drawPostgameMedals(postgame.awardCount) }
/// ```
struct PostgameState {
    /// The phase shown, 1 to 3 (`phase`).
    var phase: Int32 = 0

    /// The time before which keys are ignored, in milliseconds (`ignoreKeysTime`).
    var ignoreKeysTime: Int32 = 0

    /// The time the phase started (`starttime`).
    var startTime: Int32 = 0

    /// The time the scoreboard started turning (`scoreboardtime`).
    var scoreboardTime: Int32 = 0

    /// The server's `sv_serverid` when the results opened; they close when it changes (`serverId`).
    var serverIdentifier: Int32 = 0

    /// The client number of each player on the scoreboard (`clientNums`).
    var clientNumbers = [Int32](repeating: 0, count: 8)

    /// Each player's rank from 0, with `RANK_TIED_FLAG` for a tie (`ranks`).
    var ranks = [Int32](repeating: 0, count: 8)

    /// Each player's score (`scores`).
    var scores = [Int32](repeating: 0, count: 8)

    /// The names on the podium's three places, cut to fit 256 units (`placeNames`).
    var placeNames = ["", "", ""]

    /// The level played (`level`).
    var level: Int32 = 0

    /// The number of players on the scoreboard, at most 8 (`numClients`).
    var clientCount: Int32 = 0

    /// The tier the win completed, 0 for training, or -1 (`won`).
    var won: Int32 = 0

    /// The number of medals earned (`numAwards`).
    var awardCount: Int32 = 0

    /// Each medal earned, in the order shown (`awardsEarned`).
    var awardsEarned = [Int32](repeating: 0, count: 6)

    /// The count shown under each medal earned (`awardsLevels`).
    var awardLevels = [Int32](repeating: 0, count: 6)

    /// Whether each medal's sound has played (`playedSound`).
    var playedSound = [Bool](repeating: false, count: 6)

    /// The last tier with a film: the ordinary tiers, plus the final (`lastTier`).
    var lastTier: Int32 = 0

    /// The announcement of the winner, 0 once played (`winnerSound`).
    var winnerSound: Int32 = 0
}
