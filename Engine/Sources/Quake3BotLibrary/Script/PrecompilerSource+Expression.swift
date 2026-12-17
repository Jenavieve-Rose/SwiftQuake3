// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_precomp.c (`PC_OperatorPriority`, `PC_EvaluateTokens`, `value_t`, `operator_t`)

extension PrecompilerSource {
    /// A number of an expression waiting for its operators (`value_t`).
    struct PendingValue {
        /// The number, both ways.
        var value: ExpressionValue

        /// How many parentheses it is inside.
        var depth: Int
    }

    /// An operator of an expression waiting to be applied (`operator_t`).
    struct PendingOperator {
        /// The operator.
        var mark: Punctuation

        /// How strongly it binds (`PC_OperatorPriority`).
        var priority: Int

        /// How many parentheses it is inside.
        var depth: Int

        /// A Boolean value that indicates whether it takes one value, `!` or `~`.
        var isUnary: Bool { mark == .logicalNot || mark == .bitwiseNot }
    }

    /// The most values and operators an expression may have (`MAX_VALUES`, `MAX_OPERATORS`).
    static let maximumExpressionItems = 64

    /// Returns how strongly an operator binds, higher first; 0 for one that isn't an operator
    /// (`PC_OperatorPriority`).
    ///
    /// - Parameter mark: The operator.
    /// - Returns: Its priority, 5 to 16.
    static func priority(of mark: Punctuation) -> Int {
        switch mark {
        case .logicalNot, .bitwiseNot: 16
        case .multiply, .divide, .remainder: 15
        case .add, .subtract: 14
        case .rightShift, .leftShift: 13
        case .greaterOrEqual, .lessOrEqual, .greater, .less: 12
        case .equal, .notEqual: 11
        case .bitwiseAnd: 10
        case .bitwiseExclusiveOr: 9
        case .bitwiseOr: 8
        case .logicalAnd: 7
        case .logicalOr: 6
        case .colon, .questionMark: 5
        default: 0
        }
    }

    /// Evaluates the tokens of an expression (`PC_EvaluateTokens`).
    ///
    /// The tokens are numbers, operators, parentheses and `defined NAME` or `defined(NAME)`. Each operator is
    /// applied to whole numbers and to floating-point numbers alike, as id's evaluator did; `isInteger` only
    /// decides whether the bitwise operators are allowed. Whole numbers wrap at 32 bits. `++` and `--` give an
    /// error but go on as operators that do nothing, as id's did.
    ///
    /// - Parameters:
    ///   - tokens: The expression.
    ///   - isInteger: Whether the bitwise operators are allowed.
    /// - Returns: The value, or `nil` after an error.
    mutating func evaluateTokens(_ tokens: [ScriptToken], isInteger: Bool) -> ExpressionValue? {
        var values: [PendingValue] = []
        var operators: [PendingOperator] = []
        guard parse(tokens, isInteger: isInteger, values: &values, operators: &operators) else { return nil }
        var question = (isPending: false, value: ExpressionValue())
        while !operators.isEmpty {
            var valueIndex = 0
            var operatorIndex = 0
            while operatorIndex + 1 < operators.count {
                let current = operators[operatorIndex]
                let next = operators[operatorIndex + 1]
                if current.depth > next.depth { break }
                if current.depth == next.depth && current.priority >= next.priority { break }
                if !current.isUnary { valueIndex += 1 }
                guard valueIndex < values.count else {
                    error("mising values in #if/#elif")
                    return nil
                }
                operatorIndex += 1
            }
            let operation = operators[operatorIndex]
            guard operation.isUnary || valueIndex + 1 < values.count else {
                // id read past its list here and crashed.
                error("mising values in #if/#elif")
                return nil
            }
            let second = operation.isUnary ? ExpressionValue() : values[valueIndex + 1].value
            guard
                apply(operation.mark, to: &values[valueIndex].value, second, question: &question, isInteger: isInteger)
            else { return nil }
            if !operation.isUnary { values.remove(at: operation.mark == .questionMark ? valueIndex : valueIndex + 1) }
            operators.remove(at: operatorIndex)
        }
        return values.first?.value ?? ExpressionValue()
    }

    /// Applies an operator to the value before it and, for one of two values, the value after it.
    ///
    /// - Parameters:
    ///   - mark: The operator.
    ///   - first: The value before it, which becomes the result.
    ///   - second: The value after it; ignored for `!` and `~`.
    ///   - question: The condition of a `?` waiting for its `:`.
    ///   - isInteger: Whether the expression is whole numbers, which decides the value a `:` looks at.
    /// - Returns: `true` if the operator was applied; `false` after an error.
    private mutating func apply(
        _ mark: Punctuation, to first: inout ExpressionValue, _ second: ExpressionValue,
        question: inout (isPending: Bool, value: ExpressionValue), isInteger: Bool
    ) -> Bool {
        let compare = { (integer: Bool, float: Bool) in
            ExpressionValue(integer: integer ? 1 : 0, float: float ? 1 : 0)
        }
        switch mark {
        case .logicalNot: first = compare(first.integer == 0, first.float == 0)
        case .bitwiseNot: first.integer = ~first.integer
        case .multiply:
            first.integer = first.integer &* second.integer
            first.float *= second.float
        case .divide:
            guard second.integer != 0 && second.float != 0 else {
                error("divide by zero in #if/#elif\n")
                return false
            }
            first.integer = first.integer.dividedReportingOverflow(by: second.integer).partialValue
            first.float /= second.float
        case .remainder:
            guard second.integer != 0 else {
                error("divide by zero in #if/#elif\n")
                return false
            }
            first.integer = first.integer.remainderReportingOverflow(dividingBy: second.integer).partialValue
        case .add:
            first.integer = first.integer &+ second.integer
            first.float += second.float
        case .subtract:
            first.integer = first.integer &- second.integer
            first.float -= second.float
        case .logicalAnd:
            first = compare(first.integer != 0 && second.integer != 0, first.float != 0 && second.float != 0)
        case .logicalOr:
            first = compare(first.integer != 0 || second.integer != 0, first.float != 0 || second.float != 0)
        case .greaterOrEqual: first = compare(first.integer >= second.integer, first.float >= second.float)
        case .lessOrEqual: first = compare(first.integer <= second.integer, first.float <= second.float)
        case .equal: first = compare(first.integer == second.integer, first.float == second.float)
        case .notEqual: first = compare(first.integer != second.integer, first.float != second.float)
        case .greater: first = compare(first.integer > second.integer, first.float > second.float)
        case .less: first = compare(first.integer < second.integer, first.float < second.float)
        case .rightShift: first.integer = first.integer &>> second.integer
        case .leftShift: first.integer = first.integer &<< second.integer
        case .bitwiseAnd: first.integer &= second.integer
        case .bitwiseOr: first.integer |= second.integer
        case .bitwiseExclusiveOr: first.integer ^= second.integer
        case .colon:
            guard question.isPending else {
                error(": without ? in #if/#elif")
                return false
            }
            // id looked at the condition's whole value or its floating-point value, as the expression was, and
            // changed only that one.
            if isInteger {
                if question.value.integer == 0 { first.integer = second.integer }
            } else if question.value.float == 0 {
                first.float = second.float
            }
            question.isPending = false
        case .questionMark:
            guard !question.isPending else {
                error("? after ? in #if/#elif")
                return false
            }
            question = (true, first)
        default: break
        }
        return true
    }
}
