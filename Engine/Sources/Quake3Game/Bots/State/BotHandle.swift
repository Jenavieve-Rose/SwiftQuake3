// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.h (`bot_state_t.character`, `ms`, `gs`, `cs`, `ws`)

/// A number the bot library gives out for one of its states, typed by what it names (`int` handles,
/// `ai_main.h`).
///
/// The library numbers its characters, move states, goal states, chat states and weapon states from 1; a bot
/// state keeps one of each. id keeps them as plain `int`s with 0 for none; the port keeps each as an optional
/// handle of its own kind, so that a goal state can't be passed where a chat state goes. The kind is one of the
/// empty enums below.
///
/// ```swift
/// let goals = BotGoalStateHandle(rawValue: try allocateGoalState(client: client))
/// bots.states[client].goalState = goals
/// ```
struct BotLibraryHandle<Kind>: RawRepresentable, Hashable, Sendable {
    /// The library's number, from 1.
    let rawValue: Int32

    /// Creates a handle from the library's number, or `nil` for 0, which names nothing.
    ///
    /// - Parameter rawValue: The library's number.
    init?(rawValue: Int32) {
        guard rawValue != 0 else { return nil }
        self.rawValue = rawValue
    }
}

/// The kind of a ``BotCharacterHandle``.
enum BotCharacterKind {}

/// The kind of a ``BotMoveStateHandle``.
enum BotMoveStateKind {}

/// The kind of a ``BotGoalStateHandle``.
enum BotGoalStateKind {}

/// The kind of a ``BotChatStateHandle``.
enum BotChatStateKind {}

/// The kind of a ``BotWeaponStateHandle``.
enum BotWeaponStateKind {}

/// A bot character the library loaded (`bs->character`, `trap_BotLoadCharacter`).
typealias BotCharacterHandle = BotLibraryHandle<BotCharacterKind>

/// A bot's state in the movement AI (`bs->ms`, `trap_BotAllocMoveState`).
typealias BotMoveStateHandle = BotLibraryHandle<BotMoveStateKind>

/// A bot's state in the goal AI, with its item weights (`bs->gs`, `trap_BotAllocGoalState`).
typealias BotGoalStateHandle = BotLibraryHandle<BotGoalStateKind>

/// A bot's state in the chat AI, with its chat file and console messages (`bs->cs`, `trap_BotAllocChatState`).
typealias BotChatStateHandle = BotLibraryHandle<BotChatStateKind>

/// A bot's state in the weapon AI, with its weapon weights (`bs->ws`, `trap_BotAllocWeaponState`).
typealias BotWeaponStateHandle = BotLibraryHandle<BotWeaponStateKind>
