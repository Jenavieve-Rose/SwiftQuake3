// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_gen.c (`GeneticSelection`, `GeneticParentsAndChildSelection`)

public import Quake3Foundation

/// The bots' genetic selection: two parents chosen for their good rankings and a child for its bad one
/// (`be_ai_gen.c`).
///
/// The game ranks its bots by how well they did and has the library pick two to interbreed and one to receive
/// the result (``BotLibrary/interbreedWeightConfigurations(_:_:into:world:)``).
///
/// ```swift
/// let picked = GeneticSelection.parentsAndChild(rankings, random: &library.random) { world.print(.warning, $0) }
/// if let picked { print(picked.first, picked.second, picked.child) }
/// ```
public enum GeneticSelection {
    /// The most rankings the selection takes, the size of id's copy of them.
    public static let maximumRankingCount = 256

    /// Picks two parents with good rankings and a child with a bad one (`GeneticParentsAndChildSelection`).
    ///
    /// A ranking of −1 or less marks a bot that takes no part. Each pick is weighted by ranking, and the child is
    /// picked from the other rankings reversed (the highest of them minus each).
    ///
    /// - Parameters:
    ///   - rankings: Each bot's ranking.
    ///   - random: The library's random numbers.
    ///   - report: Called with each warning's text.
    /// - Returns: The positions of the first parent, the second parent and the child; `nil` when there are more
    ///   than 256 rankings or fewer than three that take part.
    public static func parentsAndChild(
        _ rankings: [Float], random: inout WindowsRandom, report: (String) -> Void
    ) -> (first: Int32, second: Int32, child: Int32)? {
        guard rankings.count <= maximumRankingCount else {
            report("GeneticParentsAndChildSelection: too many bots\n")
            return nil
        }
        guard rankings.filter({ $0 >= 0 }).count >= 3 else {
            report("GeneticParentsAndChildSelection: too few valid bots\n")
            return nil
        }
        var ranks = rankings
        let first = select(ranks, random: &random)
        ranks[Int(first)] = -1
        let second = select(ranks, random: &random)
        ranks[Int(second)] = -1
        var maximum: Float = 0
        for rank in ranks where rank > maximum { maximum = rank }
        for index in ranks.indices where ranks[index] >= 0 { ranks[index] = maximum - ranks[index] }
        let child = select(ranks, random: &random)
        return (first, second, child)
    }

    /// Picks a ranking with a chance in proportion to its size (`GeneticSelection`).
    ///
    /// id draws a share of the sum and never uses it, then walks the rankings subtracting each from the whole sum,
    /// so it returns the first ranking that takes part whenever any ranking is above 0. The port keeps both, so the
    /// draws come in id's order. When the sum is 0 it picks at random among the rankings that take part.
    ///
    /// - Parameters:
    ///   - rankings: The rankings, −1 or less for one that takes no part.
    ///   - random: The library's random numbers.
    /// - Returns: The position of the ranking picked.
    static func select(_ rankings: [Float], random: inout WindowsRandom) -> Int32 {
        var sum: Float = 0
        for rank in rankings where rank >= 0 { sum += rank }
        if sum > 0 {
            _ = random.nextFraction()
            for (index, rank) in rankings.enumerated() where rank >= 0 {
                sum -= rank
                if sum <= 0 { return Int32(index) }
            }
        }
        // Every ranking is 0 or takes no part: a random start, then the next that takes part.
        var index = Int32(truncatingLikeX86: Double(random.nextFraction() * Float(rankings.count)))
        for _ in rankings.indices {
            // id reads one past the end when `random()` gives exactly 1; the port reads the first ranking instead.
            if index >= rankings.count { index = 0 }
            if rankings[Int(index)] >= 0 { return index }
            index = (index + 1) % Int32(rankings.count)
        }
        return 0
    }
}
