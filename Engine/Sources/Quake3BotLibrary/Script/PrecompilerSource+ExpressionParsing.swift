// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_precomp.c (`PC_EvaluateTokens`, its first loop)

extension PrecompilerSource {
    /// Sorts an expression's tokens into values and operators, each with the depth of parentheses it is inside,
    /// checking the order of values and operators (the first loop of `PC_EvaluateTokens`).
    ///
    /// A `-` where a value is expected makes the next number negative. `defined NAME` and `defined(NAME)` are 1
    /// where the source has the define and 0 where it hasn't.
    ///
    /// - Parameters:
    ///   - tokens: The expression.
    ///   - isInteger: Whether the bitwise operators and `%` are allowed.
    ///   - values: The values, in order.
    ///   - operators: The operators, in order.
    /// - Returns: `true` if the expression is well formed; otherwise, `false`, with an error.
    mutating func parse(
        _ tokens: [ScriptToken], isInteger: Bool, values: inout [PendingValue], operators: inout [PendingOperator]
    ) -> Bool {
        var depth = 0
        var isAfterValue = false
        var isNegative = false
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            switch token.kind {
            case .name:
                guard !isAfterValue && !isNegative else {
                    error("syntax error in #if/#elif")
                    return false
                }
                guard token.text == "defined" else {
                    error("undefined name \(token.text) in #if/#elif")
                    return false
                }
                index += 1
                let hasParenthesis = index < tokens.count && tokens[index].text == "("
                if hasParenthesis { index += 1 }
                guard index < tokens.count, tokens[index].kind == .name else {
                    error("defined without name in #if/#elif")
                    return false
                }
                guard values.count < Self.maximumExpressionItems else {
                    error("out of value space\n")
                    return false
                }
                let isDefined = define(named: tokens[index].text) != nil
                values.append(
                    PendingValue(
                        value: ExpressionValue(integer: isDefined ? 1 : 0, float: isDefined ? 1 : 0), depth: depth))
                if hasParenthesis {
                    index += 1
                    guard index < tokens.count, tokens[index].text == ")" else {
                        error("defined without ) in #if/#elif")
                        return false
                    }
                }
                isAfterValue = true
            case .number:
                guard !isAfterValue else {
                    error("syntax error in #if/#elif")
                    return false
                }
                guard values.count < Self.maximumExpressionItems else {
                    error("out of value space\n")
                    return false
                }
                let integer = Int32(bitPattern: token.integerValue)
                let value =
                    isNegative
                    ? ExpressionValue(integer: 0 &- integer, float: -token.floatValue)
                    : ExpressionValue(integer: integer, float: token.floatValue)
                values.append(PendingValue(value: value, depth: depth))
                isAfterValue = true
                isNegative = false
            case .punctuation:
                guard !isNegative else {
                    error("misplaced minus sign in #if/#elif")
                    return false
                }
                let mark = token.punctuation
                if mark == .openParenthesis {
                    depth += 1
                    break
                }
                if mark == .closeParenthesis {
                    depth -= 1
                    guard depth >= 0 else {
                        error("too many ) in #if/#elsif")
                        return false
                    }
                    break
                }
                if !isInteger, let mark, Self.integerOperators.contains(mark) {
                    error("illigal operator \(token.text) on floating point operands\n")
                    return false
                }
                switch mark {
                case .logicalNot, .bitwiseNot:
                    guard !isAfterValue else {
                        error("! or ~ after value in #if/#elif")
                        return false
                    }
                case .increment, .decrement:
                    // id reported these without stopping.
                    error("++ or -- used in #if/#elif")
                case .subtract where !isAfterValue:
                    isNegative = true
                case let mark? where Self.binaryOperators.contains(mark):
                    guard isAfterValue else {
                        error("operator \(token.text) after operator in #if/#elif")
                        return false
                    }
                default:
                    error("invalid operator \(token.text) in #if/#elif")
                    return false
                }
                if !isNegative, let mark {
                    guard operators.count < Self.maximumExpressionItems else {
                        error("out of operator space\n")
                        return false
                    }
                    operators.append(PendingOperator(mark: mark, priority: Self.priority(of: mark), depth: depth))
                    isAfterValue = false
                }
            default:
                error("unknown \(token.text) in #if/#elif")
                return false
            }
            index += 1
        }
        if !isAfterValue {
            error("trailing operator in #if/#elif")
            return false
        }
        if depth != 0 {
            error("too many ( in #if/#elif")
            return false
        }
        return true
    }

    /// The operators that work only on whole numbers.
    static let integerOperators: Set<Punctuation> = [
        .bitwiseNot, .remainder, .rightShift, .leftShift, .bitwiseAnd, .bitwiseOr, .bitwiseExclusiveOr,
    ]

    /// The operators that come between two values.
    static let binaryOperators: Set<Punctuation> = [
        .subtract, .multiply, .divide, .remainder, .add, .logicalAnd, .logicalOr, .greaterOrEqual, .lessOrEqual,
        .equal, .notEqual, .greater, .less, .rightShift, .leftShift, .bitwiseAnd, .bitwiseOr, .bitwiseExclusiveOr,
        .colon, .questionMark,
    ]
}
