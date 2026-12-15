// SPDX-License-Identifier: GPL-2.0-or-later

/// The cvars that change how the world is loaded, culled, lit and sorted.
///
/// ``RenderWorld`` reads the load-time ones when a map is loaded (id latches them), and ``ViewFrontEnd`` reads
/// the rest for every view. The defaults are `tr_init.c`'s.
///
/// ```swift
/// var settings = WorldSettings()
/// settings.subdivisions = 8  // r_subdivisions 8: coarser curves
/// let world = try RenderWorld(map: map, name: "maps/q3dm1.bsp", materials: &materials, settings: settings)
/// ```
public struct WorldSettings: Equatable, Sendable {
    /// The largest distance a curve's tessellation may stray from the true curve, in world units
    /// (`r_subdivisions`).
    public var subdivisions: Float = 4

    /// The overbright bits the map's light was made for (`r_mapOverBrightBits`).
    public var mapOverbrightBits = 2

    /// A Boolean value that indicates whether surfaces are lit by their vertices instead of lightmaps
    /// (`r_vertexLight`).
    public var usesVertexLighting = false

    /// A Boolean value that indicates whether every surface is drawn without light (`r_fullbright`).
    public var isFullbright = false

    /// A Boolean value that indicates whether every surface but the sky uses the default material
    /// (`r_singleShader`).
    public var usesSingleMaterial = false

    /// The lightmap debugging mode (`r_lightmap`): 2 colours lightmaps by their brightness when they load.
    public var lightmapMode = 0

    /// The level-of-detail error budget for curves (`r_lodCurveError`); a negative value always uses the finest
    /// rows and columns.
    public var lodCurveError: Float = 250

    /// A Boolean value that indicates whether the potentially visible set is ignored (`r_novis`).
    public var ignoresVisibility = false

    /// A Boolean value that indicates whether no surface is culled (`r_nocull`).
    public var ignoresCulling = false

    /// A Boolean value that indicates whether flat faces facing away are culled (`r_facePlaneCull`).
    public var cullsFacePlanes = true

    /// A Boolean value that indicates whether curves are left out (`r_nocurves`).
    public var omitsCurves = false

    /// A Boolean value that indicates whether the visible leaves stop being updated (`r_lockpvs`).
    public var locksVisibility = false

    /// A Boolean value that indicates whether the world is drawn (`r_drawworld`).
    public var drawsWorld = true

    /// A Boolean value that indicates whether entities are drawn (`r_drawentities`).
    public var drawsEntities = true

    /// A Boolean value that indicates whether dynamic lights are drawn (`r_dynamiclight`).
    public var drawsDynamicLights = true

    /// The scale of the light grid's ambient light on entities (`r_ambientScale`).
    public var ambientScale: Float = 0.6

    /// The scale of the light grid's directed light on entities (`r_directedScale`).
    public var directedScale: Float = 1

    /// The distance to the near clipping plane, in world units (`r_znear`).
    public var nearDistance: Float = 4

    /// A Boolean value that indicates whether the colour buffer is cleared before a view, because the sky is not
    /// drawn (`r_fastsky`).
    public var usesFastSky = false

    /// The depth-bias slope factor for materials with `polygonOffset` (`r_offsetfactor`).
    public var offsetFactor: Float = -1

    /// The depth-bias constant for materials with `polygonOffset` (`r_offsetunits`).
    public var offsetUnits: Float = -2

    /// The statistics `r_speeds` prints after each frame: 0 for none, 1 for the counters, 2 for culling, 4 for
    /// dynamic lights.
    public var speeds = 0

    /// A Boolean value that indicates whether the front end splits its culling and leaf marking over the
    /// machine's cores (`com_parallel 1`) or does them one after another (`com_parallel 0`); both give the same
    /// draw surfaces in the same order (D-11).
    public var isParallel = true

    /// Creates the defaults.
    public init() {}
}
