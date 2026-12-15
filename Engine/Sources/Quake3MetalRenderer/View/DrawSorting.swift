// SPDX-License-Identifier: GPL-2.0-or-later

/// id's sort of a view's draw surfaces (`qsortFast` and `shortsort`, `tr_main.c`).
///
/// It is a quicksort lifted from Microsoft's C library: the middle element partitions, ranges of 8 or fewer are
/// sorted by selection, and the larger half waits on a stack. It is not stable, and surfaces with equal keys
/// come out in the order it leaves them, which decides how the back end batches them; so the port follows it
/// step for step rather than calling the standard library's sort.
///
/// ```swift
/// DrawSorting.sort(&surfaces, in: 0..<count)
/// ```
enum DrawSorting {
    /// The largest range sorted by selection instead of partitioning (`CUTOFF`).
    static let cutoff = 8

    /// Sorts a range of draw surfaces by their keys, as `qsortFast` does.
    ///
    /// - Parameters:
    ///   - surfaces: The surfaces, sorted in place.
    ///   - range: The range to sort.
    static func sort(_ surfaces: inout [DrawSurface], in range: Range<Int>) {
        guard range.count >= 2 else { return }
        var lowStack: [Int] = []
        var highStack: [Int] = []
        lowStack.reserveCapacity(30)
        highStack.reserveCapacity(30)
        var low = range.lowerBound
        var high = range.upperBound - 1
        while true {
            let size = high - low + 1
            if size <= cutoff {
                shortSort(&surfaces, low, high)
            } else {
                surfaces.swapAt(low + size / 2, low)
                var lowGuy = low
                var highGuy = high + 1
                while true {
                    repeat { lowGuy += 1 } while lowGuy <= high && surfaces[lowGuy].key <= surfaces[low].key
                    repeat { highGuy -= 1 } while highGuy > low && surfaces[highGuy].key >= surfaces[low].key
                    if highGuy < lowGuy { break }
                    surfaces.swapAt(lowGuy, highGuy)
                }
                surfaces.swapAt(low, highGuy)
                // The smaller part next, the larger one saved for later.
                if highGuy - 1 - low >= high - lowGuy {
                    if low + 1 < highGuy {
                        lowStack.append(low)
                        highStack.append(highGuy - 1)
                    }
                    if lowGuy < high {
                        low = lowGuy
                        continue
                    }
                } else {
                    if lowGuy < high {
                        lowStack.append(lowGuy)
                        highStack.append(high)
                    }
                    if low + 1 < highGuy {
                        high = highGuy - 1
                        continue
                    }
                }
            }
            guard let nextLow = lowStack.popLast(), let nextHigh = highStack.popLast() else { return }
            low = nextLow
            high = nextHigh
        }
    }

    /// Sorts a short range by moving the largest remaining key to its end, as `shortsort` does.
    ///
    /// - Parameters:
    ///   - surfaces: The surfaces.
    ///   - low: The first index of the range.
    ///   - high: The last index of the range, included.
    private static func shortSort(_ surfaces: inout [DrawSurface], _ low: Int, _ high: Int) {
        var high = high
        while high > low {
            var largest = low
            for index in low + 1...high where surfaces[index].key > surfaces[largest].key {
                largest = index
            }
            surfaces.swapAt(largest, high)
            high -= 1
        }
    }
}
