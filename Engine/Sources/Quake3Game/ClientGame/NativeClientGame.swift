// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

/// The `cgame` module ported to Swift: what the player sees and hears of Quake III Arena 1.32b (`code/cgame`,
/// without *Team Arena*'s `MISSIONPACK` parts, which come in Phase 17).
///
/// The client makes one each time it would load the bytecode, so what id keeps in globals and statics starts
/// afresh with it. It reaches the client only through ``services`` (id's `trap_*` calls), and the client reaches
/// it only through ``ClientGameModule`` (design doc D-5). The retail bytecode is the oracle: given the same
/// answers, this module makes the same calls on the renderer and the sound system, in the same order.
///
/// Where id does arithmetic in `float`, so does this, with the bytecode's rules (``GameMath``); its `rand` is a
/// ``GameRandom`` that starts from 0 at each load, as `bg_lib.c`'s does.
///
/// ```swift
/// var cgame = NativeClientGame(services: bridge)
/// try cgame.initialise(serverMessageNumber: 41, serverCommandSequence: 3, clientNumber: 0)
/// try cgame.drawActiveFrame(serverTime: 61_000, stereoView: 0, isDemoPlayback: false)
/// ```
public struct NativeClientGame: ~Copyable {
    /// The client's answers to the module's calls.
    let services: any ClientGameServices

    /// The copies of the module's console variables, in ``ClientGameSetting`` order.
    var settings = [GameVariable](repeating: GameVariable(handle: 0), count: ClientGameSetting.allCases.count)

    /// What the module knows of the level: the game state, the media and the players (`cgs`).
    var level = ClientGameLevel()

    /// The state of the view from frame to frame: time, snapshots and prediction (`cg`).
    var view = ClientGameView()

    /// What the 2D screen keeps from frame to frame: scores, centre prints and rewards (the rest of `cg`).
    var screen = ClientGameScreen()

    /// What the module keeps of each entity between snapshots (`cg_entities`), then the predicted local player
    /// in ``predictedSlot`` (`cg.predictedPlayerEntity`).
    var entities = [ClientEntity](repeating: ClientEntity(), count: NativeClientGame.entityCount + 1)

    /// What the module has loaded for each weapon (`cg_weapons`).
    var weapons = [WeaponInformation](repeating: WeaponInformation(), count: NativeClientGame.weaponCount)

    /// What the module has loaded for each item (`cg_items`).
    var items = [ItemInformation](repeating: ItemInformation(), count: NativeClientGame.itemCount)

    /// The smoke, explosions, gibs and scores the module draws by itself (`cg_localEntities`).
    var localEntities = LocalEntityPool()

    /// The slots in ``entities`` of the solid entities of the snapshot prediction moves through
    /// (`cg_solidEntities`).
    var solidEntities: [Int] = []

    /// The slots of its items and triggers, which prediction touches (`cg_triggerEntities`).
    var triggerEntities: [Int] = []

    /// The box of the player after the last predicted move (`mins` and `maxs` of `cg_pmove`).
    var predictionBox = Bounds(minimum: .zero, maximum: .zero)

    /// The last user command read for prediction (`cg_pmove.cmd`), kept when an older one can't be read.
    var predictionCommand = UserCommand()

    /// The marks on the world, newest first (`cg_activeMarkPolys`).
    var marks: [MarkPolygon] = []

    /// The particles, newest first (`active_particles`).
    var particles: [Particle] = []

    /// The frames of the particle animations, by animation (`shaderAnims`).
    var particleAnimations: [[Int32]] = []

    /// The seed of the turns given to smoke puffs (`seed` in `CG_SmokePuff`), which starts at 0x92.
    var smokePuffSeed: Int32 = 0x92

    /// Where the last score plum rose (`lastPos` in `CG_ScorePlum`).
    var lastScorePlumOrigin = Vector3.zero

    /// The icons the loading screen shows.
    var loading = LoadingIcons()

    /// The module's `rand`, which starts from 0 when the module loads.
    var random = GameRandom(seed: 0)

    /// The modification count of `cg_forceModel` last acted on (`forceModelModificationCount`).
    var forceModelModificationCount: Int32 = -1

    /// The modification count of `cg_drawTeamOverlay` last acted on (`drawTeamOverlayModificationCount`).
    var drawTeamOverlayModificationCount: Int32 = -1

    /// The number of entities (`MAX_GENTITIES`, `q_shared.h`).
    static let entityCount = 1024

    /// The slot in ``entities`` of the predicted local player, which draws the player (`predictedPlayerEntity`).
    static let predictedSlot = entityCount

    /// The number of weapon slots (`MAX_WEAPONS`, `q_shared.h`).
    static let weaponCount = 16

    /// The number of item slots (`MAX_ITEMS`, `bg_public.h`).
    static let itemCount = 256

    /// Creates a module that calls the client through `services`.
    ///
    /// - Parameter services: The client's answers.
    public init(services: any ClientGameServices) {
        self.services = services
    }

    /// Returns the module's copy of a console variable.
    ///
    /// - Parameter setting: The variable.
    /// - Returns: The copy, as of the last update.
    func variable(_ setting: ClientGameSetting) -> GameVariable { settings[setting.rawValue] }

    /// Prints text on the console after formatting it as the bytecode's `vsprintf` does (`CG_Printf`).
    ///
    /// - Parameters:
    ///   - format: The format, in C's `printf` style.
    ///   - arguments: The values for the format's conversions.
    func print(_ format: String, _ arguments: QVMArgument...) {
        services.print(QVMFormat.format(format, arguments: arguments))
    }

    /// Returns the error that stops the level, its text formatted as the bytecode's `vsprintf` does (`CG_Error`).
    ///
    /// - Parameters:
    ///   - format: The format, in C's `printf` style.
    ///   - arguments: The values for the format's conversions.
    /// - Returns: The error, which the caller throws.
    func error(_ format: String, _ arguments: QVMArgument...) -> EngineError {
        .drop(QVMFormat.format(format, arguments: arguments))
    }
}
