// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_weight.h (`fuzzyseperator_t`, `weight_t`, `weightconfig_t`), botlib/be_ai_weight.c
// (`FindFuzzyWeight`, `FuzzyWeight_r`, `FuzzyWeightUndecided_r`)

public import Quake3Foundation

/// One case of a fuzzy weight's switch: below which inventory count it applies, and its weight or a nested switch
/// (`fuzzyseperator_t`, `be_ai_weight.h`).
///
/// A switch on an inventory slot is a chain of cases in rising order of ``value`` (linked by ``next``), the last
/// one the default with the value 999,999. A case holds a weight, or a switch on another slot (``child``). A
/// balanced weight (``isBalance``) has a range that the undecided evaluation draws from and that evolution moves
/// within.
public struct FuzzySeparator: Sendable, Equatable {
    /// The inventory slot the switch reads (`index`).
    public var slot: Int32

    /// The count below which this case applies: the case's number, or 999,999 for the default (`value`).
    public var value: Int32

    /// A Boolean value that indicates whether the weight is `balance(weight, minimum, maximum)` (`WT_BALANCE`).
    public var isBalance = false

    /// The weight.
    public var weight: Float = 0

    /// The lowest weight of a balanced weight; equal to ``weight`` otherwise.
    public var minimumWeight: Float = 0

    /// The highest weight of a balanced weight; equal to ``weight`` otherwise.
    public var maximumWeight: Float = 0

    /// The position in ``WeightConfiguration/separators`` of the first case of this case's nested switch, if it
    /// has one instead of a weight (`child`).
    public var child: Int?

    /// The position in ``WeightConfiguration/separators`` of the switch's next case (`next`).
    public var next: Int?

    /// Creates a case with no weight.
    ///
    /// - Parameters:
    ///   - slot: The inventory slot its switch reads.
    ///   - value: The count below which it applies.
    public init(slot: Int32, value: Int32) {
        self.slot = slot
        self.value = value
    }
}

/// A named fuzzy weight: the first case of its switch, or a lone case holding its weight (`weight_t`).
public struct FuzzyWeight: Sendable, Equatable {
    /// The weight's name, which the game asks for (`name`).
    public var name: String

    /// The position in ``WeightConfiguration/separators`` of its first case (`firstseperator`).
    public var first: Int
}

/// A file of fuzzy weights: how much a bot wants each item or weapon given what it carries (`weightconfig_t`,
/// `be_ai_weight.c`).
///
/// The library reads one from a weight file (``read(_:from:)``), keeps it under a handle
/// (``WeightConfigurations``), and the goal and weapon AI evaluate a weight for an inventory: each switch picks the
/// case for the count in its slot, and a count between two cases blends their weights. The cases form a tree,
/// stored here as one array that the cases refer into by position.
///
/// ```swift
/// let number = configuration.number(ofWeightNamed: "weapon_rocketlauncher")
/// let wanted = configuration.weight(Int(number), inventory: inventory)
/// ```
public struct WeightConfiguration: Sendable, Equatable {
    /// The most weights a file may hold (`MAX_WEIGHTS`).
    public static let maximumWeightCount = 128

    /// The count of the default case, above any inventory count (`MAX_INVENTORYVALUE`).
    public static let defaultValue: Int32 = 999_999

    /// The file it was read from, below `botfiles`, cut to 63 bytes as id's `filename` is.
    public var file: String

    /// The weights in the order of the file.
    public var weights: [FuzzyWeight] = []

    /// Every case of every switch, which the weights and the cases refer to by position.
    public var separators: [FuzzySeparator] = []

    /// Creates a configuration with no weights.
    ///
    /// - Parameter file: The file it is read from.
    public init(file: String) {
        self.file = String(gameBytes: file.gameBytes.prefix(63))
    }

    /// Returns the number of the weight with a name, or −1 (`FindFuzzyWeight`).
    ///
    /// - Parameter name: The name, compared exactly.
    /// - Returns: The weight's number, or −1 when there is none.
    public func number(ofWeightNamed name: String) -> Int32 {
        weights.firstIndex { $0.name == name }.map(Int32.init) ?? -1
    }

    /// Returns a weight for an inventory (`FuzzyWeight`).
    ///
    /// ```swift
    /// let wanted = configuration.weight(3, inventory: inventory)
    /// ```
    ///
    /// - Parameters:
    ///   - number: The weight's number, from 0 to the count of ``weights`` − 1.
    ///   - inventory: The bot's inventory: a count for each slot the switches read.
    /// - Returns: The weight.
    public func weight(_ number: Int, inventory: [Int32]) -> Float {
        evaluate(weights[number].first, inventory: inventory)
    }

    /// Returns a weight for an inventory, a balanced weight drawn at random from its range
    /// (`FuzzyWeightUndecided`).
    ///
    /// Where the count falls between two cases, the first case's weight is drawn and the second's is evaluated as
    /// ``weight(_:inventory:)`` does when it is a switch, as id's code does.
    ///
    /// - Parameters:
    ///   - number: The weight's number.
    ///   - inventory: The bot's inventory.
    ///   - random: The library's random numbers, which each drawn weight advances once.
    /// - Returns: The weight.
    public func undecidedWeight(_ number: Int, inventory: [Int32], random: inout WindowsRandom) -> Float {
        evaluateUndecided(weights[number].first, inventory: inventory, random: &random)
    }

    /// Returns the count in an inventory slot, 0 for a slot the inventory doesn't have.
    ///
    /// - Parameters:
    ///   - slot: The slot.
    ///   - inventory: The inventory.
    /// - Returns: The count.
    static func count(_ slot: Int32, in inventory: [Int32]) -> Int32 {
        inventory.indices.contains(Int(slot)) ? inventory[Int(slot)] : 0
    }

    /// Returns how far a count is from one case to the next, in id's whole-number division (`FuzzyWeight_r`).
    ///
    /// id divides two `int`s and stores the quotient in a float, so the blend is 0 for every count strictly
    /// between the two cases.
    ///
    /// - Parameters:
    ///   - count: The count.
    ///   - separator: The lower case.
    ///   - next: The higher case.
    /// - Returns: The scale.
    static func scale(_ count: Int32, from separator: FuzzySeparator, to next: FuzzySeparator) -> Float {
        Float((count &- separator.value) / (next.value &- separator.value))
    }

    /// Evaluates the switch whose case is at a position (`FuzzyWeight_r`).
    ///
    /// - Parameters:
    ///   - position: The case.
    ///   - inventory: The inventory.
    /// - Returns: The weight.
    private func evaluate(_ position: Int, inventory: [Int32]) -> Float {
        let separator = separators[position]
        let count = Self.count(separator.slot, in: inventory)
        if count < separator.value {
            return separator.child.map { evaluate($0, inventory: inventory) } ?? separator.weight
        }
        guard let nextPosition = separator.next else { return separator.weight }
        let next = separators[nextPosition]
        guard count < next.value else { return evaluate(nextPosition, inventory: inventory) }
        let first = separator.child.map { evaluate($0, inventory: inventory) } ?? separator.weight
        let second = next.child.map { evaluate($0, inventory: inventory) } ?? next.weight
        let scale = Self.scale(count, from: separator, to: next)
        return scale * first + (1 - scale) * second
    }

    /// Evaluates the switch whose case is at a position, drawing balanced weights (`FuzzyWeightUndecided_r`).
    ///
    /// - Parameters:
    ///   - position: The case.
    ///   - inventory: The inventory.
    ///   - random: The library's random numbers.
    /// - Returns: The weight.
    private func evaluateUndecided(_ position: Int, inventory: [Int32], random: inout WindowsRandom) -> Float {
        let separator = separators[position]
        let count = Self.count(separator.slot, in: inventory)
        if count < separator.value {
            if let child = separator.child { return evaluateUndecided(child, inventory: inventory, random: &random) }
            return Self.draw(separator, random: &random)
        }
        guard let nextPosition = separator.next else { return separator.weight }
        let next = separators[nextPosition]
        guard count < next.value else { return evaluateUndecided(nextPosition, inventory: inventory, random: &random) }
        let first =
            if let child = separator.child {
                evaluateUndecided(child, inventory: inventory, random: &random)
            } else {
                Self.draw(separator, random: &random)
            }
        let second = next.child.map { evaluate($0, inventory: inventory) } ?? Self.draw(next, random: &random)
        let scale = Self.scale(count, from: separator, to: next)
        return scale * first + (1 - scale) * second
    }

    /// Returns a weight drawn from a case's range: `minimum + random() * (maximum − minimum)`.
    ///
    /// - Parameters:
    ///   - separator: The case.
    ///   - random: The library's random numbers, advanced once.
    /// - Returns: The weight.
    static func draw(_ separator: FuzzySeparator, random: inout WindowsRandom) -> Float {
        separator.minimumWeight + random.nextFraction() * (separator.maximumWeight - separator.minimumWeight)
    }
}
