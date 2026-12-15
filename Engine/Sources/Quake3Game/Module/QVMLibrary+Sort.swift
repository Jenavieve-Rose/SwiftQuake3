// SPDX-License-Identifier: GPL-2.0-or-later

extension QVMLibrary {
    /// Sorts the first `count` elements as the bytecode's `qsort` does: Bentley and McIlroy's quicksort, with an
    /// insertion sort for fewer than seven (`qsort`, `bg_lib.c`).
    ///
    /// The game ranks its players with a comparison that isn't an order (`SortRanks`, `g_main.c`), so the result
    /// depends on every step of the algorithm, and this one follows id's step for step: the pivot is the middle
    /// element, the median of the first, middle and last from 8 elements, and of three such medians from 41;
    /// elements equal to the pivot are gathered at both ends and swapped back to the middle; a partition that
    /// swapped nothing finishes with an insertion sort.
    ///
    /// ```swift
    /// var clients = [3, 0, 2]
    /// QVMLibrary.sort(&clients, count: clients.count) { $0 < $1 ? -1 : $0 > $1 ? 1 : 0 }
    /// ```
    ///
    /// - Parameters:
    ///   - elements: The elements; those from `count` on are left alone.
    ///   - count: How many to sort.
    ///   - compare: Returns a negative number when its first argument goes first, a positive one when its second
    ///     does, and 0 when either may.
    public static func sort<Element>(
        _ elements: inout [Element], count: Int, by compare: (Element, Element) -> Int
    ) {
        sort(&elements, from: 0, count: count, by: compare)
    }

    /// Sorts `count` elements from `start` (`qsort`, `bg_lib.c`).
    ///
    /// - Parameters:
    ///   - elements: The elements.
    ///   - start: The first element to sort.
    ///   - count: How many to sort.
    ///   - compare: The comparison, as ``sort(_:count:by:)`` takes it.
    private static func sort<Element>(
        _ elements: inout [Element], from start: Int, count: Int, by compare: (Element, Element) -> Int
    ) {
        var first = start
        var count = count
        while true {
            if count < 7 {
                insertionSort(&elements, from: first, count: count, by: compare)
                return
            }
            elements.swapAt(first, pivot(of: elements, from: first, count: count, by: compare))
            let (equalLow, low, high, equalHigh, hasSwapped) = partition(
                &elements, from: first, count: count, by: compare)
            if !hasSwapped {
                insertionSort(&elements, from: first, count: count, by: compare)
                return
            }
            let end = first + count
            var size = min(equalLow - first, low - equalLow)
            swapBlocks(&elements, first, low - size, count: size)
            size = min(equalHigh - high, end - equalHigh - 1)
            swapBlocks(&elements, low, end - size, count: size)
            if low - equalLow > 1 { sort(&elements, from: first, count: low - equalLow, by: compare) }
            guard equalHigh - high > 1 else { return }
            // id loops here rather than recursing.
            count = equalHigh - high
            first = end - count
        }
    }

    /// Returns the element to split on: the median of three, or for more than 40 elements the median of three
    /// medians (the choice of `pm` in `qsort`, `bg_lib.c`).
    ///
    /// - Parameters:
    ///   - elements: The elements.
    ///   - first: The first element being sorted.
    ///   - count: How many are being sorted, at least 7.
    ///   - compare: The comparison, as ``sort(_:count:by:)`` takes it.
    /// - Returns: The index of the element to split on.
    private static func pivot<Element>(
        of elements: [Element], from first: Int, count: Int, by compare: (Element, Element) -> Int
    ) -> Int {
        let order = { (left: Int, right: Int) in compare(elements[left], elements[right]) }
        var middle = first + count / 2
        guard count > 7 else { return middle }
        var low = first
        var high = first + count - 1
        if count > 40 {
            let step = count / 8
            low = medianOfThree(low, low + step, low + 2 * step, by: order)
            middle = medianOfThree(middle - step, middle, middle + step, by: order)
            high = medianOfThree(high - 2 * step, high - step, high, by: order)
        }
        return medianOfThree(low, middle, high, by: order)
    }

    /// Splits the elements after the first around it, moving those equal to it to both ends (the partition loop
    /// of `qsort`, `bg_lib.c`).
    ///
    /// - Parameters:
    ///   - elements: The elements, with the element to split on first.
    ///   - first: The first element being sorted.
    ///   - count: How many are being sorted.
    ///   - compare: The comparison, as ``sort(_:count:by:)`` takes it.
    /// - Returns: Where the run of equal elements at the start ends, where the lower and upper scans stopped,
    ///   where the run of equal elements at the end starts, and whether anything moved.
    private static func partition<Element>(
        _ elements: inout [Element], from first: Int, count: Int, by compare: (Element, Element) -> Int
    ) -> (equalLow: Int, low: Int, high: Int, equalHigh: Int, hasSwapped: Bool) {
        var hasSwapped = false
        var equalLow = first + 1
        var low = first + 1
        var high = first + count - 1
        var equalHigh = high
        while true {
            while low <= high {
                let result = compare(elements[low], elements[first])
                if result > 0 { break }
                if result == 0 {
                    hasSwapped = true
                    elements.swapAt(equalLow, low)
                    equalLow += 1
                }
                low += 1
            }
            while low <= high {
                let result = compare(elements[high], elements[first])
                if result < 0 { break }
                if result == 0 {
                    hasSwapped = true
                    elements.swapAt(high, equalHigh)
                    equalHigh -= 1
                }
                high -= 1
            }
            if low > high { break }
            elements.swapAt(low, high)
            hasSwapped = true
            low += 1
            high -= 1
        }
        return (equalLow, low, high, equalHigh, hasSwapped)
    }

    /// Sorts `count` elements from `start` by moving each back past those that compare greater.
    ///
    /// - Parameters:
    ///   - elements: The elements.
    ///   - start: The first element to sort.
    ///   - count: How many to sort.
    ///   - compare: The comparison.
    private static func insertionSort<Element>(
        _ elements: inout [Element], from start: Int, count: Int, by compare: (Element, Element) -> Int
    ) {
        guard count > 1 else { return }
        for next in (start + 1)..<(start + count) {
            var place = next
            while place > start && compare(elements[place - 1], elements[place]) > 0 {
                elements.swapAt(place, place - 1)
                place -= 1
            }
        }
    }

    /// Returns the index of the median of three elements, by id's sequence of comparisons (`med3`).
    ///
    /// - Parameters:
    ///   - first: The first element's index.
    ///   - second: The second's.
    ///   - third: The third's.
    ///   - order: The comparison of the elements at two indices.
    /// - Returns: One of the three indices.
    private static func medianOfThree(
        _ first: Int, _ second: Int, _ third: Int, by order: (Int, Int) -> Int
    ) -> Int {
        if order(first, second) < 0 {
            return order(second, third) < 0 ? second : order(first, third) < 0 ? third : first
        }
        return order(second, third) > 0 ? second : order(first, third) < 0 ? first : third
    }

    /// Swaps two runs of elements, one pair at a time from the front (`vecswap`).
    ///
    /// - Parameters:
    ///   - elements: The elements.
    ///   - first: The start of one run.
    ///   - second: The start of the other.
    ///   - count: How many pairs to swap; none when it is 0 or less.
    private static func swapBlocks<Element>(_ elements: inout [Element], _ first: Int, _ second: Int, count: Int) {
        for offset in 0..<max(count, 0) { elements.swapAt(first + offset, second + offset) }
    }
}
