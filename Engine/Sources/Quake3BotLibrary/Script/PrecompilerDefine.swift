// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_precomp.h (`define_t`, `DEFINE_FIXED`, `BUILTIN_*`), botlib/l_precomp.c
// (`PC_FindDefineParm`, `PC_AddBuiltinDefines`)

/// A macro the bot library's precompiler knows: a `#define`, a global define, or one of the built-in names
/// (`define_t`, `l_precomp.h`).
///
/// ``PrecompilerSource`` makes defines from `#define` lines and from the text given to
/// ``Precompiler/addGlobalDefine(_:)``, and expands a define where its name is read. A define with parameters is
/// expanded only where `(` and arguments follow its name.
///
/// ```swift
/// if var source = precompiler.loadSource("items.c") {
///     source.addBuiltinDefines()
/// }
/// ```
public struct PrecompilerDefine: Sendable, Equatable {
    /// The define's name, compared case-sensitively.
    public var name: String

    /// A Boolean value that indicates whether the define can't be undefined or redefined (`DEFINE_FIXED`): true for
    /// the built-in names.
    public var isFixed = false

    /// The built-in value the define stands for, or `nil` for one whose value is ``tokens``.
    public var builtin: BuiltinDefine?

    /// The names of the define's parameters, in order, as name tokens without white space.
    public var parameters: [ScriptToken] = []

    /// The tokens the define stands for, without white space before them.
    public var tokens: [ScriptToken] = []

    /// A Boolean value that indicates whether the define was written with parentheses after its name
    /// (`numparms` > 0).
    ///
    /// id counted parameters only, so `#define F() x` takes no arguments and `F` alone expands to `x`.
    var takesArguments: Bool { !parameters.isEmpty }

    /// Creates a define with no value.
    ///
    /// - Parameter name: The define's name.
    init(name: String) { self.name = name }

    /// Returns the position of the parameter with a name, or `nil` if there is none (`PC_FindDefineParm`).
    ///
    /// - Parameter name: The name, compared case-sensitively.
    /// - Returns: The parameter's index, from 0.
    func parameterIndex(of name: String) -> Int? { parameters.firstIndex { $0.text == name } }
}

/// A value the precompiler works out where a built-in name is read (`BUILTIN_*`, `l_precomp.h`).
///
/// The bot library defines these names only when asked (`PC_AddBuiltinDefines`), which id's code never does.
public enum BuiltinDefine: Int32, Sendable, CaseIterable {
    /// `__LINE__`: the number of the line the name is on (`BUILTIN_LINE`).
    case line = 1

    /// `__FILE__`: the name of the script being read, as a name token (`BUILTIN_FILE`).
    case file = 2

    /// `__DATE__`: today's date in quotes, `"Mmm dd yyyy"`, as a name token (`BUILTIN_DATE`).
    case date = 3

    /// `__TIME__`: the time of day in quotes, `"hh:mm:ss"`, as a name token (`BUILTIN_TIME`).
    case time = 4

    /// The name the precompiler gives the value.
    public var name: String {
        switch self {
        case .line: "__LINE__"
        case .file: "__FILE__"
        case .date: "__DATE__"
        case .time: "__TIME__"
        }
    }
}
