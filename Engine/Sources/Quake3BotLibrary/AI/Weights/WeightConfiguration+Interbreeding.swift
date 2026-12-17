// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_weight.c (`InterbreedFuzzySeperator_r`, `InterbreedWeightConfigs`)

extension WeightConfiguration {
    /// Sets each balanced weight of a configuration to the mean of two others' (`InterbreedWeightConfigs`).
    ///
    /// The three must have the same shape. id's walk has two slips the port keeps: inside a nested switch it
    /// takes the second parent's cases for both parents, and it raises the child's minimum, not lowers it, to a
    /// weight above it. A mismatch stops the weight it is found in with an error and goes on with the next.
    ///
    /// ```swift
    /// child.interbreed(first, second) { world.print(.error, $0) }
    /// ```
    ///
    /// - Parameters:
    ///   - first: One parent.
    ///   - second: The other parent.
    ///   - report: Called with each error's text.
    public mutating func interbreed(
        _ first: WeightConfiguration, _ second: WeightConfiguration, report: (String) -> Void
    ) {
        guard first.weights.count == second.weights.count, first.weights.count == weights.count else {
            report("cannot interbreed weight configs, unequal numweights\n")
            return
        }
        for index in weights.indices {
            _ = interbreed(
                (first, first.weights[index].first), (second, second.weights[index].first), weights[index].first,
                report: report)
        }
    }

    /// Interbreeds a case and the cases after it (`InterbreedFuzzySeperator_r`).
    ///
    /// - Parameters:
    ///   - first: A parent and the position of its case.
    ///   - second: The other parent and the position of its case.
    ///   - position: The position of the child's case in this configuration.
    ///   - report: Called with each error's text.
    /// - Returns: `true` if the cases matched; otherwise, `false`.
    private mutating func interbreed(
        _ first: (configuration: WeightConfiguration, position: Int),
        _ second: (configuration: WeightConfiguration, position: Int), _ position: Int, report: (String) -> Void
    ) -> Bool {
        let one = first.configuration.separators[first.position]
        let two = second.configuration.separators[second.position]
        if one.child != nil {
            guard let twoChild = two.child, let outChild = separators[position].child else {
                report("cannot interbreed weight configs, unequal child\n")
                return false
            }
            guard
                interbreed((second.configuration, twoChild), (second.configuration, twoChild), outChild, report: report)
            else { return false }
        } else if one.isBalance {
            guard two.isBalance, separators[position].isBalance else {
                report("cannot interbreed weight configs, unequal balance\n")
                return false
            }
            var out = separators[position]
            out.weight = (one.weight + two.weight) / 2
            if out.weight > out.maximumWeight { out.maximumWeight = out.weight }
            if out.weight > out.minimumWeight { out.minimumWeight = out.weight }
            separators[position] = out
        }
        if let oneNext = one.next {
            guard let twoNext = two.next, let outNext = separators[position].next else {
                report("cannot interbreed weight configs, unequal next\n")
                return false
            }
            return interbreed(
                (first.configuration, oneNext), (second.configuration, twoNext), outNext, report: report)
        }
        return true
    }
}
