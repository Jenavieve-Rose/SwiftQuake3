// SPDX-License-Identifier: GPL-2.0-or-later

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
}
