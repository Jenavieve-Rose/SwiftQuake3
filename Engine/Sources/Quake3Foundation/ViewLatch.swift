// SPDX-License-Identifier: GPL-2.0-or-later
import Synchronization

/// The mouse movement a frame hasn't seen yet, shared by the host, the client and the renderer, so the renderer
/// can turn the frame's view by it just before the GPU gets the frame (late latching, `r_lateLatch`).
///
/// The host counts every pointer movement it receives (``addPointer(horizontal:vertical:)``) and marks how much
/// of it a frame takes (``markTaken()``). The client says each frame how many degrees a count turns the view
/// (``setRates(yaw:pitch:)``), as `CL_MouseMove` (`cl_input.c`) would turn it, or `0` when the mouse doesn't turn
/// the view. The renderer keeps the frame's ``Basis`` and, as it hands the frame to the GPU, asks how far the
/// view has turned since (``turn(since:limit:)``). The game's own view angles are never changed: the next frame
/// takes the same movement in the usual way.
///
/// ```swift
/// let latch = ViewLatch()
/// latch.addPointer(horizontal: 12, vertical: -3)
/// latch.markTaken()
/// latch.setRates(yaw: -0.11, pitch: 0.11)
/// let basis = latch.basis()
/// latch.addPointer(horizontal: 4, vertical: 0)
/// let turn = basis.map { latch.turn(since: $0, limit: 5) }  // (-0.44, 0)
/// ```
public final class ViewLatch: Sendable {
    /// What a frame was made from: the pointer movement it took and how far a count turns its view.
    ///
    /// ``ViewLatch/basis()`` makes one as the frame is finished, and ``ViewLatch/turn(since:limit:)`` measures
    /// from it.
    public struct Basis: Equatable, Sendable {
        /// The pointer's total movement in counts, horizontal then vertical, when the frame took its events.
        public var taken: SIMD2<Int64>

        /// The degrees of yaw one horizontal count adds, negative because moving right turns right.
        public var yawPerCount: Float

        /// The degrees of pitch one vertical count adds, positive looking down; `0` without mouse look.
        public var pitchPerCount: Float

        /// Creates a basis.
        ///
        /// - Parameters:
        ///   - taken: The pointer's total movement in counts when the frame took its events.
        ///   - yawPerCount: The degrees of yaw one horizontal count adds.
        ///   - pitchPerCount: The degrees of pitch one vertical count adds.
        public init(taken: SIMD2<Int64>, yawPerCount: Float, pitchPerCount: Float) {
            self.taken = taken
            self.yawPerCount = yawPerCount
            self.pitchPerCount = pitchPerCount
        }
    }

    /// The counts and rates behind the lock.
    private struct State {
        /// The pointer's total movement in counts since the latch was made.
        var total = SIMD2<Int64>.zero

        /// The total when the latest frame took its events.
        var taken = SIMD2<Int64>.zero

        /// The degrees of yaw and pitch one count turns the view, or zeros when the mouse doesn't turn it.
        var rates = SIMD2<Float>.zero
    }

    /// The shared state.
    private let state = Mutex(State())

    /// Creates a latch with no movement counted and the mouse not turning the view.
    public init() {}

    /// Adds pointer movement the host has just received.
    ///
    /// - Parameters:
    ///   - horizontal: The counts to the right.
    ///   - vertical: The counts down, as the client's mouse events count them.
    public func addPointer(horizontal: Int32, vertical: Int32) {
        state.withLock { $0.total &+= SIMD2(Int64(horizontal), Int64(vertical)) }
    }

    /// Records that the host has handed every movement counted so far to the client.
    public func markTaken() {
        state.withLock { $0.taken = $0.total }
    }

    /// Sets how many degrees one count turns the view in the frame being made.
    ///
    /// - Parameters:
    ///   - yaw: The degrees of yaw one horizontal count adds, or `0`.
    ///   - pitch: The degrees of pitch one vertical count adds, or `0`.
    public func setRates(yaw: Float, pitch: Float) {
        state.withLock { $0.rates = SIMD2(yaw, pitch) }
    }

    /// Returns the frame's basis; returns `nil` when the mouse doesn't turn its view.
    public func basis() -> Basis? {
        state.withLock { state in
            guard state.rates != .zero else { return nil }
            return Basis(taken: state.taken, yawPerCount: state.rates.x, pitchPerCount: state.rates.y)
        }
    }

    /// Returns how far the view has turned since a frame took its events: yaw then pitch, in degrees.
    ///
    /// Movement a later frame has already taken still counts: it is measured from the frame's own basis.
    ///
    /// - Parameters:
    ///   - basis: The frame's basis.
    ///   - limit: The most either angle may turn, in degrees; larger turns are held to it.
    /// - Returns: The yaw and pitch to add to the frame's view.
    public func turn(since basis: Basis, limit: Float) -> SIMD2<Float> {
        let moved = state.withLock { $0.total &- basis.taken }
        let turn = SIMD2(Float(moved.x) * basis.yawPerCount, Float(moved.y) * basis.pitchPerCount)
        return pointwiseMin(pointwiseMax(turn, SIMD2(repeating: -limit)), SIMD2(repeating: limit))
    }
}
