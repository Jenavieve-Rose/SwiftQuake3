// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_script.h (`P_*`), botlib/l_script.c (`default_punctuations`, `PS_CreatePunctuationTable`)

/// A punctuation mark the bot library's script reader knows, the subtype of a token of kind
/// ``ScriptTokenKind/punctuation`` (`P_*`, `l_script.h`).
///
/// The raw value is id's number. ``allCases`` is in the order of id's table (`default_punctuations`), longer marks
/// first, which decides which mark the reader takes where several start alike: `>>=` before `>=`, `>>` and `>`.
///
/// ```swift
/// if token.punctuation == .openBrace { depth += 1 }
/// ```
public enum Punctuation: Int32, Sendable, CaseIterable {
    /// Shift right and assign: `>>=` (`P_RSHIFT_ASSIGN`).
    case rightShiftAssign = 1

    /// Shift left and assign: `<<=` (`P_LSHIFT_ASSIGN`).
    case leftShiftAssign = 2

    /// A variable number of parameters: `...` (`P_PARMS`).
    case parameters = 3

    /// The precompiler's merge of two tokens: `##` (`P_PRECOMPMERGE`).
    case merge = 4

    /// Logical and: `&&` (`P_LOGIC_AND`).
    case logicalAnd = 5

    /// Logical or: `||` (`P_LOGIC_OR`).
    case logicalOr = 6

    /// Greater than or equal to: `>=` (`P_LOGIC_GEQ`).
    case greaterOrEqual = 7

    /// Less than or equal to: `<=` (`P_LOGIC_LEQ`).
    case lessOrEqual = 8

    /// Equal to: `==` (`P_LOGIC_EQ`).
    case equal = 9

    /// Not equal to: `!=` (`P_LOGIC_UNEQ`).
    case notEqual = 10

    /// Multiply and assign: `*=` (`P_MUL_ASSIGN`).
    case multiplyAssign = 11

    /// Divide and assign: `/=` (`P_DIV_ASSIGN`).
    case divideAssign = 12

    /// Take the remainder and assign: `%=` (`P_MOD_ASSIGN`).
    case remainderAssign = 13

    /// Add and assign: `+=` (`P_ADD_ASSIGN`).
    case addAssign = 14

    /// Subtract and assign: `-=` (`P_SUB_ASSIGN`).
    case subtractAssign = 15

    /// Increment: `++` (`P_INC`).
    case increment = 16

    /// Decrement: `--` (`P_DEC`).
    case decrement = 17

    /// Bitwise and, and assign: `&=` (`P_BIN_AND_ASSIGN`).
    case bitwiseAndAssign = 18

    /// Bitwise or, and assign: `|=` (`P_BIN_OR_ASSIGN`).
    case bitwiseOrAssign = 19

    /// Bitwise exclusive or, and assign: `^=` (`P_BIN_XOR_ASSIGN`).
    case bitwiseExclusiveOrAssign = 20

    /// Shift right: `>>` (`P_RSHIFT`).
    case rightShift = 21

    /// Shift left: `<<` (`P_LSHIFT`).
    case leftShift = 22

    /// A member through a pointer: `->` (`P_POINTERREF`).
    case pointerMember = 23

    /// C++'s scope: `::` (`P_CPP1`).
    case scope = 24

    /// C++'s member through a member pointer: `.*` (`P_CPP2`).
    case memberPointer = 25

    /// Multiply: `*` (`P_MUL`).
    case multiply = 26

    /// Divide: `/` (`P_DIV`).
    case divide = 27

    /// Remainder: `%` (`P_MOD`).
    case remainder = 28

    /// Add: `+` (`P_ADD`).
    case add = 29

    /// Subtract, or a minus sign: `-` (`P_SUB`).
    case subtract = 30

    /// Assign: `=` (`P_ASSIGN`).
    case assign = 31

    /// Bitwise and: `&` (`P_BIN_AND`).
    case bitwiseAnd = 32

    /// Bitwise or: `|` (`P_BIN_OR`).
    case bitwiseOr = 33

    /// Bitwise exclusive or: `^` (`P_BIN_XOR`).
    case bitwiseExclusiveOr = 34

    /// Bitwise not: `~` (`P_BIN_NOT`).
    case bitwiseNot = 35

    /// Logical not: `!` (`P_LOGIC_NOT`).
    case logicalNot = 36

    /// Greater than: `>` (`P_LOGIC_GREATER`).
    case greater = 37

    /// Less than: `<` (`P_LOGIC_LESS`).
    case less = 38

    /// A member: `.` (`P_REF`).
    case member = 39

    /// A comma: `,` (`P_COMMA`).
    case comma = 40

    /// A semicolon: `;` (`P_SEMICOLON`).
    case semicolon = 41

    /// A colon: a label, or the second half of a conditional: `:` (`P_COLON`).
    case colon = 42

    /// A question mark: the first half of a conditional: `?` (`P_QUESTIONMARK`).
    case questionMark = 43

    /// An opening parenthesis: `(` (`P_PARENTHESESOPEN`).
    case openParenthesis = 44

    /// A closing parenthesis: `)` (`P_PARENTHESESCLOSE`).
    case closeParenthesis = 45

    /// An opening brace: `{` (`P_BRACEOPEN`).
    case openBrace = 46

    /// A closing brace: `}` (`P_BRACECLOSE`).
    case closeBrace = 47

    /// An opening square bracket: `[` (`P_SQBRACKETOPEN`).
    case openBracket = 48

    /// A closing square bracket: `]` (`P_SQBRACKETCLOSE`).
    case closeBracket = 49

    /// A backslash, which continues a precompiler line: `\` (`P_BACKSLASH`).
    case backslash = 50

    /// The precompiler's sign, which starts a directive or stringizes a parameter: `#` (`P_PRECOMP`).
    case precompiler = 51

    /// A dollar sign, which starts `$evalint` and `$evalfloat`: `$` (`P_DOLLAR`).
    case dollar = 52

    /// The mark's characters.
    public var text: String {
        switch self {
        case .rightShiftAssign: ">>="
        case .leftShiftAssign: "<<="
        case .parameters: "..."
        case .merge: "##"
        case .logicalAnd: "&&"
        case .logicalOr: "||"
        case .greaterOrEqual: ">="
        case .lessOrEqual: "<="
        case .equal: "=="
        case .notEqual: "!="
        case .multiplyAssign: "*="
        case .divideAssign: "/="
        case .remainderAssign: "%="
        case .addAssign: "+="
        case .subtractAssign: "-="
        case .increment: "++"
        case .decrement: "--"
        case .bitwiseAndAssign: "&="
        case .bitwiseOrAssign: "|="
        case .bitwiseExclusiveOrAssign: "^="
        case .rightShift: ">>"
        case .leftShift: "<<"
        case .pointerMember: "->"
        case .scope: "::"
        case .memberPointer: ".*"
        case .multiply: "*"
        case .divide: "/"
        case .remainder: "%"
        case .add: "+"
        case .subtract: "-"
        case .assign: "="
        case .bitwiseAnd: "&"
        case .bitwiseOr: "|"
        case .bitwiseExclusiveOr: "^"
        case .bitwiseNot: "~"
        case .logicalNot: "!"
        case .greater: ">"
        case .less: "<"
        case .member: "."
        case .comma: ","
        case .semicolon: ";"
        case .colon: ":"
        case .questionMark: "?"
        case .openParenthesis: "("
        case .closeParenthesis: ")"
        case .openBrace: "{"
        case .closeBrace: "}"
        case .openBracket: "["
        case .closeBracket: "]"
        case .backslash: "\\"
        case .precompiler: "#"
        case .dollar: "$"
        }
    }
}
