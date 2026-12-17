// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Foundation
import Quake3TestSupport

/// The weight verbs of `Reference/id/bots_weights.c`, run on the port's weight configurations.
extension IntelligenceReplay {
    /// The counts an inventory's slots are drawn below, one picked at random for each slot (`DrawInventory`).
    static let inventoryLimits = [1, 4, 250, 1000]

    /// Runs a step that reaches the weight configurations.
    ///
    /// A verb on an empty slot does nothing, but `weights`, `weightdump` and `weightshutdown`, as in the harness.
    ///
    /// - Parameter step: The step.
    mutating func runWeightStep(_ step: ReferenceTrace.Step) {
        let slot = step.fields.isEmpty ? 0 : Int(Self.integer(step.field(0)))
        if step.verb == "weights" {
            slots[slot] = library.readWeightConfiguration(step.field(1), world: world)
            writeWeights(slot)
            return
        }
        if step.verb == "weightdump" { return writeWeights(slot) }
        if step.verb == "weightshutdown" {
            library.shutDownWeights()
            slots = slots.map { _ in nil }
            return
        }
        guard let handle = slots[slot] else { return }
        switch step.verb {
        case "weightfind": write("find", String(library.weights[handle].number(ofWeightNamed: step.field(1))))
        case "weighteval", "weightundecided":
            evaluate(
                handle, seed: Self.integer(step.field(1)), count: Int(Self.integer(step.field(2))),
                isUndecided: step.verb == "weightundecided")
        case "weightevolve": library.evolveWeightConfiguration(handle)
        case "weightbreed":
            guard let second = slots[Int(Self.integer(step.field(1)))],
                let child = slots[Int(Self.integer(step.field(2)))]
            else { return }
            library.interbreedWeightConfigurations(handle, second, into: child, world: world)
        case "weightscale": library.weights[handle].scale(weightNamed: step.field(1), by: Self.float(step.field(2)))
        case "weightrange": library.weights[handle].scaleBalanceRange(by: Self.float(step.field(1)))
        case "weightfree":
            library.freeWeightConfiguration(handle)
            slots[slot] = nil
        default: break
        }
    }

    /// Writes the weights of a slot: a `weights` row with their number and file, then a `weight` row for each.
    ///
    /// - Parameter slot: The slot.
    mutating func writeWeights(_ slot: Int) {
        guard let handle = slots[slot] else { return write("weights", "0") }
        let configuration = library.weights[handle]
        write("weights", String(configuration.weights.count), configuration.file)
        for (number, weight) in configuration.weights.enumerated() {
            write("weight", String(number), weight.name, Self.cases(from: weight.first, in: configuration))
        }
    }

    /// Writes each weight of a configuration for drawn inventories, one row for each inventory.
    ///
    /// - Parameters:
    ///   - handle: The configuration.
    ///   - seed: The seed of the draws (`Q_rand`).
    ///   - count: The number of inventories.
    ///   - isUndecided: Whether balanced weights are drawn (`FuzzyWeightUndecided`) rather than taken.
    mutating func evaluate(_ handle: WeightConfigurationHandle, seed: Int32, count: Int, isUndecided: Bool) {
        var draws = AASDraws(seed: seed)
        for draw in 0..<count {
            let inventory = (0..<256).map { _ in Int32(draws.choice(Self.inventoryLimits[draws.choice(4)])) }
            let weightCount = library.weights[handle].weights.count
            let values = (0..<weightCount).map { number in
                isUndecided
                    ? library.undecidedWeight(handle, number, inventory: inventory)
                    : library.weights[handle].weight(number, inventory: inventory)
            }
            write(
                isUndecided ? "undecided" : "fuzzy", String(draw),
                values.map(\.bitPattern.eightHexadecimalDigits).joined(separator: " "))
        }
    }

    /// Returns the cases of a switch as the harness writes them: `[slot value type weight minimum maximum]` for
    /// each, the floats as bits, and a nested switch in braces after its case (`WriteCases`).
    ///
    /// ```swift
    /// IntelligenceReplay.cases(from: weight.first, in: configuration)  // "[0 999999 0 40a00000 40a00000 40a00000]"
    /// ```
    ///
    /// - Parameters:
    ///   - position: The first case.
    ///   - configuration: The configuration holding the cases.
    /// - Returns: The text.
    static func cases(from position: Int, in configuration: WeightConfiguration) -> String {
        var text = ""
        var next: Int? = position
        while let position = next {
            let separator = configuration.separators[position]
            text += "[\(separator.slot) \(separator.value) \(separator.isBalance ? 1 : 0) "
            text +=
                [separator.weight, separator.minimumWeight, separator.maximumWeight]
                .map(\.bitPattern.eightHexadecimalDigits).joined(separator: " ") + "]"
            if let child = separator.child { text += "{" + cases(from: child, in: configuration) + "}" }
            next = separator.next
        }
        return text
    }
}
