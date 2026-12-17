// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_precomp.c (`PC_Evaluate`, `PC_DollarEvaluate`)

extension PrecompilerSource {
    /// The value of a precompiler expression: worked out both as a whole number and in floating point, as id's
    /// evaluator did.
    struct ExpressionValue: Sendable, Equatable {
        /// The value as a 32-bit whole number, `long` in id's Windows build.
        var integer: Int32 = 0

        /// The value as a `double`.
        var float: Double = 0
    }

    /// Reads the rest of the line after `#if`, `#elif`, `#eval` or `#evalfloat` and evaluates it (`PC_Evaluate`).
    ///
    /// Defines in it are expanded into the line as it is read; `defined` keeps the name after it.
    ///
    /// - Parameter isInteger: Whether the expression is whole numbers, which allows the bitwise operators.
    /// - Returns: The value, or `nil` after an error.
    mutating func evaluate(isInteger: Bool) -> ExpressionValue? {
        var token = ScriptToken()
        guard readLine(into: &token) else {
            error("no value after #if/#elif")
            return nil
        }
        var tokens: [ScriptToken] = []
        var isAfterDefined = false
        repeat {
            guard collect(token, into: &tokens, isAfterDefined: &isAfterDefined) else { return nil }
        } while readLine(into: &token)
        return evaluateTokens(tokens, isInteger: isInteger)
    }

    /// Reads `( … )` after `$evalint` or `$evalfloat`, across lines, and evaluates it (`PC_DollarEvaluate`).
    ///
    /// The first token is taken as the `(` without being looked at, as in id's code.
    ///
    /// - Parameter isInteger: Whether the expression is whole numbers.
    /// - Returns: The value, or `nil` after an error.
    mutating func evaluateDollar(isInteger: Bool) -> ExpressionValue? {
        var token = ScriptToken()
        guard readSourceToken(into: &token) else {
            error("no leading ( after $evalint/$evalfloat")
            return nil
        }
        guard readSourceToken(into: &token) else {
            error("nothing to evaluate")
            return nil
        }
        var depth = 1
        var tokens: [ScriptToken] = []
        var isAfterDefined = false
        repeat {
            if token.kind == .number || token.kind == .punctuation {
                if token.text.hasPrefix("(") {
                    depth += 1
                } else if token.text.hasPrefix(")") {
                    depth -= 1
                }
                if depth <= 0 { break }
            }
            guard collect(token, into: &tokens, isAfterDefined: &isAfterDefined) else { return nil }
        } while readSourceToken(into: &token)
        return evaluateTokens(tokens, isInteger: isInteger)
    }

    /// Adds a token of an expression to the list to evaluate, or expands the define it names into the source.
    ///
    /// - Parameters:
    ///   - token: The token.
    ///   - tokens: The expression's tokens so far.
    ///   - isAfterDefined: Whether the last name kept was `defined`, so that this name is kept as it is.
    /// - Returns: `true` if the token was taken; `false` after an error.
    private mutating func collect(
        _ token: ScriptToken, into tokens: inout [ScriptToken], isAfterDefined: inout Bool
    ) -> Bool {
        switch token.kind {
        case .name:
            if isAfterDefined {
                isAfterDefined = false
                tokens.append(token)
            } else if token.text == "defined" {
                isAfterDefined = true
                tokens.append(token)
            } else {
                guard let define = define(named: token.text) else {
                    error("can't evaluate \(token.text), not defined")
                    return false
                }
                return expandIntoSource(define, at: token)
            }
        case .number, .punctuation:
            tokens.append(token)
        default:
            error("can't evaluate \(token.text)")
            return false
        }
        return true
    }
}
