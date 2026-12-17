// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_weight.c (`EvolveFuzzySeperator_r`, `EvolveWeightConfig`, `ScaleFuzzySeperator_r`,
// `ScaleWeight`, `ScaleFuzzySeperatorBalanceRange_r`, `ScaleFuzzyBalanceRange`, `InterbreedFuzzySeperator_r`,
// `InterbreedWeightConfigs`)

public import Quake3Foundation

extension WeightConfiguration {
    /// Moves every balanced weight at random within its range, now and then beyond it (`EvolveWeightConfig`).
    ///
    /// For each balanced weight one draw decides a mutation (less than 0.01), and a second, `crandom()`, how far
    /// it moves: up to the whole range for a mutation, half of it otherwise, in double precision as id's
    /// `crandom()` is. A weight that leaves its range widens it.
    ///
    /// - Parameter random: The library's random numbers.
    public mutating func evolve(random: inout WindowsRandom) {
        for weight in weights { evolve(weight.first, random: &random) }
    }

    /// Evolves a case and, after it, the cases that follow it (`EvolveFuzzySeperator_r`).
    ///
    /// - Parameters:
    ///   - position: The case.
    ///   - random: The library's random numbers.
    private mutating func evolve(_ position: Int, random: inout WindowsRandom) {
        if let child = separators[position].child {
            evolve(child, random: &random)
        } else if separators[position].isBalance {
            var separator = separators[position]
            let range = Double(separator.maximumWeight - separator.minimumWeight)
            let isLeap = Double(random.nextFraction()) < 0.01
            let change = 2.0 * (Double(random.nextFraction()) - 0.5) * range
            separator.weight = Float(Double(separator.weight) + (isLeap ? change : change * 0.5))
            if separator.weight < separator.minimumWeight {
                separator.minimumWeight = separator.weight
            } else if separator.weight > separator.maximumWeight {
                separator.maximumWeight = separator.weight
            }
            separators[position] = separator
        }
        if let next = separators[position].next { evolve(next, random: &random) }
    }

    /// Sets every balanced weight of one weight to a share of the sum of its bounds, kept within them
    /// (`ScaleWeight`).
    ///
    /// - Parameters:
    ///   - name: The weight's name; nothing changes when there is none.
    ///   - scale: The share, kept between 0 and 1.
    public mutating func scale(weightNamed name: String, by scale: Float) {
        var scale = scale
        if scale < 0 {
            scale = 0
        } else if scale > 1 {
            scale = 1
        }
        guard let weight = weights.first(where: { $0.name == name }) else { return }
        self.scale(weight.first, by: scale)
    }

    /// Scales a case and the cases after it (`ScaleFuzzySeperator_r`).
    ///
    /// - Parameters:
    ///   - position: The case.
    ///   - scale: The share.
    private mutating func scale(_ position: Int, by scale: Float) {
        if let child = separators[position].child {
            self.scale(child, by: scale)
        } else if separators[position].isBalance {
            var separator = separators[position]
            separator.weight = (separator.maximumWeight + separator.minimumWeight) * scale
            if separator.weight < separator.minimumWeight {
                separator.weight = separator.minimumWeight
            } else if separator.weight > separator.maximumWeight {
                separator.weight = separator.maximumWeight
            }
            separators[position] = separator
        }
        if let next = separators[position].next { self.scale(next, by: scale) }
    }

    /// Narrows or widens the range of every balanced weight around its middle (`ScaleFuzzyBalanceRange`).
    ///
    /// - Parameter scale: The factor, kept between 0 and 100.
    public mutating func scaleBalanceRange(by scale: Float) {
        var scale = scale
        if scale < 0 {
            scale = 0
        } else if scale > 100 {
            scale = 100
        }
        for weight in weights { scaleBalanceRange(weight.first, by: scale) }
    }

    /// Scales the range of a case and of the cases after it (`ScaleFuzzySeperatorBalanceRange_r`).
    ///
    /// - Parameters:
    ///   - position: The case.
    ///   - scale: The factor.
    private mutating func scaleBalanceRange(_ position: Int, by scale: Float) {
        if let child = separators[position].child {
            scaleBalanceRange(child, by: scale)
        } else if separators[position].isBalance {
            var separator = separators[position]
            let middle = Float(Double(separator.minimumWeight + separator.maximumWeight) * 0.5)
            separator.maximumWeight = middle + (separator.maximumWeight - middle) * scale
            separator.minimumWeight = middle + (separator.minimumWeight - middle) * scale
            if separator.maximumWeight < separator.minimumWeight { separator.maximumWeight = separator.minimumWeight }
            separators[position] = separator
        }
        if let next = separators[position].next { scaleBalanceRange(next, by: scale) }
    }
}
