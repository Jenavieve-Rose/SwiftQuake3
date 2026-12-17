// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_public.h (`BOTLIB_*`), server/sv_game.c (`SV_GameSystemCalls`)

/// One of the bot library's system calls from the game module, numbered 200 and up (`BOTLIB_*`, `g_public.h`).
///
/// The game's own calls are ``GameImport``; ``GameBridge`` asks `SharedSystemCall` first, then ``GameImport``,
/// then this. Each family is an enum of its own, whose raw value is the call's number and whose `signature` is the
/// kinds of argument words `SV_GameSystemCalls` reads for it; the switches over them have no default, so a call
/// without a handler doesn't compile (test T14.7).
///
/// ```swift
/// if let call = BotLibraryCall(number: 403) {
///     call.signature  // "ii"
/// }
/// ```
enum BotLibraryCall: Hashable, Sendable {
    /// Setup, variables, frames and the server's bot clients.
    case core(BotCoreCall)

    /// The precompiler.
    case script(BotScriptCall)

    /// The area awareness system.
    case navigation(BotNavigationCall)

    /// The elementary actions.
    case action(BotActionCall)

    /// The AI.
    case intelligence(BotIntelligenceCall)

    /// Creates the call with a system call's number.
    ///
    /// ```swift
    /// BotLibraryCall(number: 304)  // .navigation(.isInitialized)
    /// ```
    ///
    /// - Parameter number: The system call's number.
    init?(number: Int32) {
        if let call = BotCoreCall(rawValue: number) {
            self = .core(call)
        } else if let call = BotScriptCall(rawValue: number) {
            self = .script(call)
        } else if let call = BotNavigationCall(rawValue: number) {
            self = .navigation(call)
        } else if let call = BotActionCall(rawValue: number) {
            self = .action(call)
        } else if let call = BotIntelligenceCall(rawValue: number) {
            self = .intelligence(call)
        } else {
            return nil
        }
    }

    /// The system call's number.
    var number: Int32 {
        switch self {
        case .core(let call): call.rawValue
        case .script(let call): call.rawValue
        case .navigation(let call): call.rawValue
        case .action(let call): call.rawValue
        case .intelligence(let call): call.rawValue
        }
    }

    /// The kinds of the call's argument words in order: `i` for an integer, `f` for a float and `a` for an
    /// address, as `SV_GameSystemCalls` reads `args[n]`, `VMF(n)` and `VMA(n)`.
    var signature: String {
        switch self {
        case .core(let call): call.signature
        case .script(let call): call.signature
        case .navigation(let call): call.signature
        case .action(let call): call.signature
        case .intelligence(let call): call.signature
        }
    }

    /// Every call, family by family, each family in the order of its numbers.
    static var allCases: [BotLibraryCall] {
        BotCoreCall.allCases.map(Self.core) + BotScriptCall.allCases.map(Self.script)
            + BotNavigationCall.allCases.map(Self.navigation) + BotActionCall.allCases.map(Self.action)
            + BotIntelligenceCall.allCases.map(Self.intelligence)
    }
}
