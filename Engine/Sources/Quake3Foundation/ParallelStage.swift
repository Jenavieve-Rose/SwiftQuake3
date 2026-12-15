// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Synchronization

/// A stage of work that transforms each element of an input on its own, all at once or one after another (D-11).
///
/// The design's determinism rule says a parallel stage is a pure function of an immutable input, writes only its
/// own slot, and merges in index order, so no result depends on scheduling. A stage built on ``map(_:isParallel:_:)``
/// keeps that rule by construction: the transform sees one input and returns one output, and the outputs come back
/// in the inputs' order whichever task finished first. With `isParallel` off (`com_parallel 0`) the same transform
/// runs serially on the caller, which is the check every parallel stage is tested against.
///
/// ```swift
/// let views = await ParallelStage.map(jobs, isParallel: isParallel) { job in job.visibleEntities(in: scene) }
/// ```
public enum ParallelStage {
    /// Returns the results of a transform applied to each input, in the inputs' order.
    ///
    /// In parallel, each input is transformed in a child task of a task group. A single input, or none, is
    /// transformed on the caller, as nothing would be gained.
    ///
    /// - Parameters:
    ///   - inputs: The inputs, which the transform only reads.
    ///   - isParallel: Whether to transform the inputs at once (`com_parallel 1`) or one after another.
    ///   - transform: The work for one input, called once for each, from any thread when `isParallel` is set; it
    ///     must depend on nothing but its input.
    /// - Returns: The outputs, the first input's first.
    public static func map<Input: Sendable, Output: Sendable>(
        _ inputs: [Input], isParallel: Bool, _ transform: @escaping @Sendable (Input) -> Output
    ) async -> [Output] {
        guard isParallel, inputs.count > 1 else { return inputs.map(transform) }
        return await withTaskGroup(of: (Int, Output).self) { group in
            for (index, input) in inputs.enumerated() {
                group.addTask { (index, transform(input)) }
            }
            var outputs = [Output?](repeating: nil, count: inputs.count)
            for await (index, output) in group { outputs[index] = output }
            return outputs.compactMap { $0 }
        }
    }

    /// Returns the results of a transform applied to each input, in the inputs' order, before returning to the
    /// caller.
    ///
    /// The synchronous form of ``map(_:isParallel:_:)`` for stages inside a call that can't wait, such as the
    /// renderer's front end, which the client calls in the middle of its frame. In parallel the inputs are spread
    /// over the machine's cores with `DispatchQueue.concurrentPerform`, and each output is stored in its input's
    /// slot, so the order never depends on which finished first.
    ///
    /// ```swift
    /// let culled = ParallelStage.mapNow(ParallelStage.ranges(count: candidates.count), isParallel: isParallel) {
    ///     range in culler.cull(candidates[range])
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - inputs: The inputs, which the transform only reads.
    ///   - isParallel: Whether to transform the inputs at once (`com_parallel 1`) or one after another.
    ///   - transform: The work for one input, called once for each, from any thread when `isParallel` is set; it
    ///     must depend on nothing but its input.
    /// - Returns: The outputs, the first input's first.
    public static func mapNow<Input: Sendable, Output: Sendable>(
        _ inputs: [Input], isParallel: Bool, _ transform: @Sendable (Input) -> Output
    ) -> [Output] {
        guard isParallel, inputs.count > 1 else { return inputs.map(transform) }
        let outputs = Mutex([Output?](repeating: nil, count: inputs.count))
        DispatchQueue.concurrentPerform(iterations: inputs.count) { index in
            let output = transform(inputs[index])
            outputs.withLock { $0[index] = output }
        }
        return outputs.withLock { slots in slots.compactMap(\.self) }
    }

    /// Returns consecutive ranges that cover `0..<count`, each of `size` elements but the last.
    ///
    /// The ranges depend only on `count` and `size`, never on the machine, so the work a stage splits by them
    /// and the merge that follows are the same on every run.
    ///
    /// ```swift
    /// ParallelStage.ranges(count: 10, size: 4)  // [0..<4, 4..<8, 8..<10]
    /// ```
    ///
    /// - Parameters:
    ///   - count: The number of elements, 0 or more.
    ///   - size: The elements of each range, 1 or more.
    /// - Returns: The ranges in order; none when `count` is 0.
    public static func ranges(count: Int, size: Int = 256) -> [Range<Int>] {
        stride(from: 0, to: count, by: max(size, 1)).map { $0..<min($0 + max(size, 1), count) }
    }
}
