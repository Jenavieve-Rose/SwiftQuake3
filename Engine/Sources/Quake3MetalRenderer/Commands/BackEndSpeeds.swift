// SPDX-License-Identifier: GPL-2.0-or-later

/// What the back end counts for `r_speeds` (`backEndCounters_t`, `tr_local.h`).
///
/// ``FramePlanner`` zeroes them as it starts a plan and counts as it batches, so after a plan they describe that
/// frame. id printed them at the next frame's end, which the scene renderer keeps.
///
/// ```swift
/// let triangles = planner.speeds.indexes / 3
/// ```
public struct BackEndSpeeds: Equatable, Sendable {
    /// The batches drawn (`c_shaders`).
    public var batches = 0

    /// The draw surfaces of every 3D view (`c_surfaces`).
    public var surfaces = 0

    /// The points of every batch (`c_vertexes`).
    public var vertices = 0

    /// The indexes of every batch (`c_indexes`).
    public var indexes = 0

    /// The indexes of every batch times its passes, dynamic lights' passes added (`c_totalIndexes`).
    public var totalIndexes = 0

    /// The points dynamic lights were projected onto (`c_dlightVertexes`).
    public var lightVertices = 0

    /// The indexes dynamic lights' passes drew (`c_dlightIndexes`).
    public var lightIndexes = 0

    /// The flares the frame's views added (`c_flareAdds`).
    public var flareAdds = 0

    /// The flares whose depth the frame tested (`c_flareTests`).
    public var flareTests = 0

    /// The flares the frame drew (`c_flareRenders`).
    public var flareRenders = 0

    /// Creates zeroed counters.
    public init() {}
}
