// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
import Quake3Foundation
public import Quake3Game

/// What one view found: where it looks from, its lights, and the range of its sorted draw surfaces.
///
/// ``ViewFrontEnd/render(_:scene:world:materials:models:screenHeight:)`` returns one for each view it draws.
/// The draw surfaces stay in the front end's storage, ``ViewFrontEnd/drawSurfaces``, which is reused from frame
/// to frame; ``draws`` says where this view's are.
public struct RenderedView: Equatable, Sendable {
    /// The client's view.
    public var view: RenderView

    /// The view's parameters, with the far plane fitted to what it sees.
    public var parameters: ViewParameters

    /// The cluster the view is in, as the front end last marked it, or -1 outside the map.
    public var cluster: Int

    /// The lights the view draws: the scene's, or none when dynamic lights are off.
    public var lights: [DynamicLight]

    /// The scene's entities, in the order their numbers in the sort keys count, with mesh models' frames as the
    /// front end checked them.
    public var entities: [RenderEntity]

    /// The light of each entity the front end lit, by entity number, `nil` for the others; empty when entities
    /// weren't drawn.
    public var entityLights: [EntityLight?]

    /// Where the view's sorted surfaces are in ``ViewFrontEnd/drawSurfaces``.
    public var draws: Range<Int>

    /// The view's shadow-mapped model shadows under `cg_shadows 4` (doc D-22); empty otherwise and for a portal's
    /// view.
    public var modelShadows = ModelShadowList()

    /// The view through the portal or mirror it sees, drawn before it; at most one, and never one inside a portal
    /// view (`R_MirrorViewBySurface`, `tr_main.c`).
    public var portalViews: [RenderedView] = []
}

/// The renderer's front end: it walks the world and the scene for a view and sorts what it finds (`tr_main.c`,
/// `tr_world.c`, `tr_scene.c`).
///
/// One value lives as long as the renderer. Like id's `tr` it remembers which leaves it marked visible, so that a
/// view from the same cluster with the same area mask marks nothing again, and which view last added each
/// surface, so that a surface in several leaves is drawn once. Each view:
///
/// 1. marks the leaves its cluster can see through the open areas (`R_MarkLeaves`);
/// 2. walks the tree inside the frustum, culls each surface by its kind and finds the lights that touch it
///    (`R_RecursiveWorldNode`, `R_AddWorldSurface`);
/// 3. adds the scene's polygons, fits the far plane, and adds the entities (`R_GenerateDrawSurfs`);
/// 4. sorts the view's draw surfaces with id's quicksort (`R_SortDrawSurfs`).
///
/// ```swift
/// var frontEnd = ViewFrontEnd(settings: WorldSettings())
/// frontEnd.load(world)
/// frontEnd.beginFrame()
/// if let view = try frontEnd.render(view, scene: scene, world: world, materials: materials, models: models,
///                                   screenHeight: 480) {
///     for surface in frontEnd.drawSurfaces[view.draws] { … }
/// }
/// ```
public struct ViewFrontEnd: Sendable {
    /// The most draw surfaces a frame holds; past it, new ones overwrite the oldest (`MAX_DRAWSURFS`).
    public static let maximumDrawSurfaces = 0x10000

    /// The cvars the front end reads at each view.
    public var settings: WorldSettings

    /// What the front end counted since the counters were last taken, for `r_speeds` (`tr.pc`).
    public internal(set) var speeds = FrontEndSpeeds()

    /// The draw surfaces of every view this frame, in a ring of ``maximumDrawSurfaces``.
    public internal(set) var drawSurfaces: [DrawSurface]

    /// How many draw surfaces this frame's views have added, counting those the ring has overwritten.
    public private(set) var frameDrawCount = 0

    /// Warnings found while drawing, for the console.
    public var notices: [ConsoleNotice] = []

    /// The number of times the leaves were marked; a node is visible when its mark equals it (`tr.visCount`).
    var markCount = 0

    /// The cluster whose leaves were last marked (`tr.viewCluster`); 0 at start, as id's zeroed `tr` has it.
    var markedCluster = 0

    /// A Boolean value that indicates whether the next view marks again whatever its cluster.
    ///
    /// id does so once, because the `modified` flag of `r_showcluster` starts set.
    var mustMark = true

    /// The area mask of the last view with a world, by which the next decides whether its areas changed.
    var areaMask = [UInt8](repeating: 0, count: 32)

    /// Each node's mark (`mnode_t.visframe`).
    var nodeMarks: [Int] = []

    /// The number of the current view, counted twice for each as id does (`tr.viewCount`).
    var viewCount = 0

    /// The view that last added each surface (`msurface_t.viewCount`).
    var surfaceViews: [Int] = []

    /// The current view's parameters while it is drawn.
    var parameters = ViewParameters(origin: .zero, axis: .identity, fieldOfView: .zero, viewport: .zero)

    /// The space of what is being added: the world's, or an entity's (`tr.or`).
    var orientation = Orientation.world(viewOrigin: .zero)

    /// The entity being added, or ``SortKey/worldEntity`` (`tr.currentEntityNum`).
    var currentEntity = SortKey.worldEntity

    /// The current view's lights.
    var lights: [DynamicLight] = []

    /// The surfaces the walk found and culling has yet to judge, kept between views for their storage.
    var candidates: [SurfaceCandidate] = []

    /// The view's entities as the back end draws them: the scene's, with mesh models' frames checked.
    var viewEntities: [RenderEntity] = []

    /// The light of each entity in ``viewEntities`` that was lit this view, `nil` for the others
    /// (`ambientLight`, `directedLight` and `lightDir` of `trRefEntity_t`).
    var entityLights: [EntityLight?] = []

    /// The models of the view that cast shadow-mapped shadows under `cg_shadows 4`, as ``addMesh(_:handle:entity:context:)``
    /// found them (doc D-22).
    var shadowCandidates: [ModelShadowCandidate] = []

    /// Creates a front end with an empty ring of draw surfaces.
    ///
    /// - Parameter settings: The cvars.
    public init(settings: WorldSettings) {
        self.settings = settings
        drawSurfaces = Array(
            repeating: DrawSurface(key: SortKey(sortedIndex: 0, entity: 0, fog: 0, dynamicLight: 0), source: .world(0)),
            count: Self.maximumDrawSurfaces)
    }

    /// Makes room for a new world's marks; the marked cluster and counts carry over, as in id.
    ///
    /// - Parameter world: The world just loaded.
    public mutating func load(_ world: RenderWorld) {
        nodeMarks = Array(repeating: 0, count: world.nodes.count)
        surfaceViews = Array(repeating: 0, count: world.surfaces.count)
    }

    /// Starts a frame's list of draw surfaces at the start of the ring (`R_ToggleSmpFrame`).
    public mutating func beginFrame() { frameDrawCount = 0 }

    /// Returns the indices, among the leaves, of the leaves the last view marked visible.
    ///
    /// - Parameter world: The world.
    /// - Returns: The leaves in order; leaf 0 is ``RenderWorld/nodes``'s first leaf.
    /// - Complexity: O(*n*) in the world's nodes.
    public func visibleLeaves(in world: RenderWorld) -> [Int] {
        (world.decisionNodeCount..<nodeMarks.count).filter { nodeMarks[$0] == markCount }.map {
            $0 - world.decisionNodeCount
        }
    }

    /// Returns the warnings found since the last call, and forgets them.
    ///
    /// - Returns: The warnings, oldest first.
    public mutating func takeNotices() -> [ConsoleNotice] {
        defer { notices.removeAll() }
        return notices
    }

    /// Adds a draw surface to the frame's ring (`R_AddDrawSurf`).
    ///
    /// - Parameters:
    ///   - source: What it draws.
    ///   - material: The material.
    ///   - fog: The fog volume, 0 for none.
    ///   - dynamicLight: 1 when a light touches it; otherwise, 0.
    ///   - lightBits: The lights that touch it, a bit each, for the back end.
    mutating func addDraw(
        _ source: DrawSource, material: Material, fog: Int, dynamicLight: Int, lightBits: UInt32 = 0
    ) {
        let key = SortKey(
            sortedIndex: material.sortedIndex, entity: currentEntity, fog: fog, dynamicLight: dynamicLight)
        drawSurfaces[frameDrawCount & (Self.maximumDrawSurfaces - 1)] = DrawSurface(
            key: key, source: source, lightBits: lightBits)
        frameDrawCount += 1
    }

    /// Returns the material for a handle the client gave, or the default with a warning when it is out of range
    /// (`R_GetShaderByHandle`, `tr_shader.c`).
    ///
    /// - Parameters:
    ///   - handle: The handle.
    ///   - materials: The registry.
    /// - Returns: The material.
    mutating func material(_ handle: Int32, in materials: MaterialRegistry) -> Material {
        guard handle >= 0, Int(handle) < materials.count else {
            notices.append(ConsoleNotice("R_GetShaderByHandle: out of range hShader '\(handle)'\n"))
            return materials[materials.defaultMaterial]
        }
        return materials[MaterialHandle(rawValue: Int(handle))]
    }
}

/// What the front end counts for `r_speeds` (`frontEndCounters_t`, `tr_local.h`).
///
/// The counters grow over every view of a frame; ``ViewFrontEnd/takeSpeeds()`` returns and zeroes them when the
/// frame ends, as `R_PerformanceCounters` did. Each triple of cull results is in, clipped and out.
///
/// ```swift
/// let speeds = frontEnd.takeSpeeds()
/// print("\(speeds.leaves) leafs")
/// ```
public struct FrontEndSpeeds: Equatable, Sendable {
    /// The leaves the world's walk reached (`c_leafs`).
    public var leaves = 0

    /// Patches whose bounding sphere was inside, clipped and outside the frustum (`c_sphere_cull_patch_*`).
    public var patchSphereCulls = SIMD3<Int>.zero

    /// Patches whose box was then inside, clipped and outside the frustum (`c_box_cull_patch_*`).
    public var patchBoxCulls = SIMD3<Int>.zero

    /// Models whose frames' spheres were inside, clipped and outside the frustum (`c_sphere_cull_md3_*`).
    public var modelSphereCulls = SIMD3<Int>.zero

    /// Models whose frames' box was then inside, clipped and outside the frustum (`c_box_cull_md3_*`).
    public var modelBoxCulls = SIMD3<Int>.zero

    /// Surfaces a dynamic light reached (`c_dlightSurfaces`).
    public var dynamicLightSurfaces = 0

    /// Faces and patches every light near them missed (`c_dlightSurfacesCulled`).
    public var dynamicLightSurfacesCulled = 0

    /// The cluster the leaves were last marked from (`tr.viewCluster`).
    public var viewCluster = -1

    /// The far plane of the last view (`tr.viewParms.zFar`).
    public var farDistance: Float = 0

    /// Creates zeroed counters.
    public init() {}

    /// Adds another set of culling counters to these, as one task's counts join the view's.
    ///
    /// - Parameter other: The counters to add; only the patch culls and the light surfaces are summed.
    mutating func add(_ other: FrontEndSpeeds) {
        patchSphereCulls &+= other.patchSphereCulls
        patchBoxCulls &+= other.patchBoxCulls
        dynamicLightSurfaces += other.dynamicLightSurfaces
        dynamicLightSurfacesCulled += other.dynamicLightSurfacesCulled
    }
}

extension ViewFrontEnd {
    /// Returns the counters gathered since the last call and zeroes them, keeping the last view's cluster.
    ///
    /// - Returns: The counters.
    public mutating func takeSpeeds() -> FrontEndSpeeds {
        var taken = speeds
        taken.viewCluster = markedCluster
        speeds = FrontEndSpeeds()
        speeds.farDistance = taken.farDistance
        return taken
    }
}
