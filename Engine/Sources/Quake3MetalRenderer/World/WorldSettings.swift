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

    /// A Boolean value that indicates whether the player's view is turned by the mouse movement that comes after
    /// the frame took its events, just before the GPU gets it (`r_lateLatch`, the port's own; ``LatchedView``).
    ///
    /// While it is set, the first view of the world in a frame culls with a frustum ``LatchedView/limit`` wider on
    /// every side, so that turning the picture shows nothing that wasn't drawn.
    public var latchesView = false

    /// A Boolean value that indicates whether the sky is drawn in front of everything, to show how much of it a
    /// view draws (`r_showsky`).
    public var showsSky = false

    /// A Boolean value that indicates whether portals and mirrors draw the view through them (`r_noportals 0`).
    ///
    /// They never do with ``usesFastSky``, as in id.
    public var drawsPortals = true

    /// A Boolean value that indicates whether a view that sees a portal draws only the view through it, to show
    /// what it holds (`r_portalOnly`).
    public var drawsPortalOnly = false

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

    /// How quickly models drop to coarser levels with distance, at most 20 (`r_lodscale`).
    public var lodScale: Float = 5

    /// Levels added to every model's choice; 1 or 2 draws coarser models (`r_lodbias`).
    public var lodBias = 0

    /// Which shadows models cast (`cg_shadows`, which id's renderer reads as `r_shadows`).
    ///
    /// 0 draws none, 1 blobs that the client game draws itself, 2 stencil volumes, 3 planar shadows on the ground.
    public var shadows = 1

    /// A Boolean value that indicates whether the map's flares are drawn (`r_flares`).
    ///
    /// id's 1.32b never adds them, whatever `r_flares` says, so the default, 0, draws as id did: see
    /// `Reference/DIFFERENCES.md`.
    public var drawsFlares = false

    /// How fog is drawn (`r_fog`); id's fog by default.
    public var fog = FogMode.vertex

    /// The number of dynamic lights a frame gives shadow maps to under volumetric fog (`r_fogShadowLights`), 0 to
    /// ``ShadowMaps/maximumLights``.
    ///
    /// The brightest lights of the frame's main view get them, for their shafts through the fog (doc D-21).
    public var fogShadowLights = 4

    /// The distance at which volumetric fog's haze, a thin fog everywhere, is opaque, in world units
    /// (`r_fogHaze`); 0, the default, is no haze.
    ///
    /// Haze is white and lit like the map's fogs, so light shafts show outside the fog volumes too (doc D-21).
    public var fogHaze: Float = 0

    /// The size of a flare's glow, in 640ths of the view's width, before the part that grows near the viewer
    /// (`r_flareSize`).
    public var flareSize: Float = 40

    /// How quickly a flare brightens and dims, in its whole range per second (`r_flareFade`).
    public var flareFade: Float = 7

    /// The width of a rail's rings, in units (`r_railWidth`).
    public var railWidth: Int32 = 16

    /// The width of a rail's core, in units (`r_railCoreWidth`).
    public var railCoreWidth: Int32 = 6

    /// The length of each of a rail's rings, in units (`r_railSegmentLength`).
    public var railSegmentLength: Float = 32

    /// A Boolean value that indicates whether every batch's triangles are outlined in white over everything
    /// (`r_showtris`).
    public var showsTriangles = false

    /// A Boolean value that indicates whether every batch's normals are drawn as white lines 2 units long over
    /// everything (`r_shownormals`).
    public var showsNormals = false

    /// Creates the defaults.
    public init() {}
}
