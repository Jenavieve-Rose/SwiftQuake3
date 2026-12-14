// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Foundation

/// What to move through a map, and what stops it (the parameters of `CM_BoxTrace` and `CM_TransformedBoxTrace`,
/// `cm_trace.c`).
///
/// ```swift
/// var query = TraceQuery(start: feet, end: feet - Vector3(0, 0, 18), box: player, mask: [.solid, .playerClip])
/// query.shape = .capsule
/// let ground = map.trace(query, using: &workspace).plane
/// ```
public struct TraceQuery: Equatable, Sendable {
    /// The shape that moves.
    public enum Shape: CaseIterable, Sendable {
        /// A box, or a point when it has no size.
        case box

        /// An upright capsule as high as the box, as wide as the box is along x, or as it is high when that is less.
        case capsule
    }

    /// The curved surfaces that stop a trace.
    public struct CurveOptions: OptionSet, Sendable {
        /// The options' bits, which have no meaning to id.
        public let rawValue: UInt8

        /// Creates options from their bits.
        ///
        /// - Parameter rawValue: The bits.
        public init(rawValue: UInt8) { self.rawValue = rawValue }

        /// Curves stop things at all (`cm_noCurves` is 0).
        public static let solid = CurveOptions(rawValue: 1)

        /// Curves stop points too, such as bullets (`cm_playerCurveClip` is 1).
        public static let points = CurveOptions(rawValue: 2)

        /// Curves stop everything, as they do unless a player cheats.
        public static let all: CurveOptions = [.solid, .points]
    }

    /// Where ``box`` is at the start, in world units.
    public var start: Vector3

    /// Where ``box`` would be at the end if nothing were in the way, in world units.
    ///
    /// When it is the same as ``start``, the trace tells only whether something is there already.
    public var end: Vector3

    /// The box that moves, or that the capsule fills, relative to ``start``.
    public var box: Bounds

    /// The shape that moves.
    public var shape: Shape

    /// The contents that stop the trace.
    ///
    /// Others are passed through.
    public var mask: ContentFlags

    /// What to trace against.
    public var model: ClipModel

    /// Where ``model`` is, or `nil` for a model that is where the map has it.
    public var placement: ModelPlacement?

    /// The curved surfaces that stop the trace.
    public var curves: CurveOptions

    /// Creates a query.
    ///
    /// - Parameters:
    ///   - start: Where the box is at the start, in world units.
    ///   - end: Where it would be at the end.
    ///   - box: The box that moves. Without one, a point does.
    ///   - shape: The shape that moves.
    ///   - mask: The contents that stop the trace.
    ///   - model: What to trace against.
    ///   - placement: Where the model is, or `nil` for a model that is where the map has it.
    ///   - curves: The curved surfaces that stop the trace.
    public init(
        start: Vector3, end: Vector3, box: Bounds = Bounds(minimum: .zero, maximum: .zero), shape: Shape = .box,
        mask: ContentFlags, model: ClipModel = .world, placement: ModelPlacement? = nil, curves: CurveOptions = .all
    ) {
        self.start = start
        self.end = end
        self.box = box
        self.shape = shape
        self.mask = mask
        self.model = model
        self.placement = placement
        self.curves = curves
    }
}
