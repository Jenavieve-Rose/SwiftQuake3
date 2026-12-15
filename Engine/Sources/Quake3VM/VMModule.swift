// SPDX-License-Identifier: GPL-2.0-or-later

/// One of the three game modules that id shipped as bytecode.
///
/// The raw value is the module's name in its file, `vm/<name>.qvm`.
///
/// ```swift
/// VMModule.game.path          // "vm/qagame.qvm"
/// VMModule.game.variableName  // "vm_game"
/// ```
public enum VMModule: String, CaseIterable, Sendable {
    /// The rules of the game, which the server runs.
    case game = "qagame"

    /// What the player sees and hears in the game, which the client runs.
    case clientGame = "cgame"

    /// The menus, which the client runs.
    case userInterface = "ui"

    /// The path of the module's file in the game's folders.
    public var path: String { "vm/\(rawValue).qvm" }

    /// The console variable that says how the module runs (`VM_Init`).
    public var variableName: String {
        switch self {
        case .game: "vm_game"
        case .clientGame: "vm_cgame"
        case .userInterface: "vm_ui"
        }
    }
}

/// How a game module runs (`vmInterpret_t`, `qcommon.h`).
///
/// The player chooses with ``VMModule/variableName``. All three give the same game.
///
/// ```swift
/// VMExecution(variableValue: 2)  // .translated
/// ```
public enum VMExecution: Sendable {
    /// As the engine's own Swift, which the phases that port each module add.
    ///
    /// The game module's is `NativeGame`, which the server runs from Phase 7 on (complete with step 7.7f); a
    /// module whose port hasn't come yet runs ``translated``.
    case native

    /// As bytecode, one instruction at a time.
    case interpreted

    /// As Swift made from the bytecode by `q3tool vm translate`, or interpreted when there is none for the file.
    case translated

    /// Creates a way to run from a variable's value.
    ///
    /// - Parameter variableValue: 0 for native code, and 2 or more for a translation. Anything else interprets.
    public init(variableValue: Int32) {
        self =
            switch variableValue {
            case 0: .native
            case 2...: .translated
            default: .interpreted
            }
    }
}
