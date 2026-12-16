// SPDX-License-Identifier: GPL-2.0-or-later
public import Metal
public import Quake3Assets
public import Quake3Foundation
public import simd

/// The one place that says how Quake's coordinates, depth, winding and image rows become Metal's.
///
/// 1.32b drew with OpenGL, whose conventions its maths assumed. Metal differs in two of them: clip-space depth
/// runs from 0 to *w* instead of −*w* to *w*, and the viewport's origin is its top-left corner instead of its
/// bottom-left. Everything else the renderer does goes through these members, so the differences are handled
/// here and nowhere else (chunk 9.2). The calibration scene (``CalibrationScene``, test T9.1) proves each one
/// by drawing objects whose places on screen follow from Quake's own rules.
///
/// - **Axes.** The world has +X forward, +Y left and +Z up. ``viewMatrix(origin:axis:)`` turns it into
///   OpenGL's eye space (+X right, +Y up, looking down −Z), and ``projectionMatrix(fieldOfViewX:fieldOfViewY:zNear:zFar:)``
///   into Metal's clip space.
/// - **Depth.** Nearer is smaller; the depth buffer starts at ``clearDepth`` and a fragment passes with
///   ``depthCompare``. ``DepthRange/weapon`` squeezes the view weapon in front of everything.
/// - **Winding.** A surface's front is the side its vertices go round clockwise when seen from it
///   (`WindingPlane`, `cm_polylib.c`). ``frontFacing`` and ``cullMode(for:isMirror:)`` keep that meaning.
/// - **Texture origin.** Texture coordinate (0, 0) is the first texel of an image's top row, as id uploads
///   images; ``upload(_:into:)`` writes rows top first and nothing flips them.
///
/// ```swift
/// let clip = Calibration.projectionMatrix(fieldOfViewX: 90, fieldOfViewY: 73.74, zNear: 4, zFar: 4096)
///     * Calibration.viewMatrix(origin: view.origin, axis: view.axis)
/// encoder.setFrontFacing(Calibration.frontFacing)
/// encoder.setCullMode(Calibration.cullMode(for: material.culling, isMirror: false))
/// ```
public enum Calibration {
    /// The span of the depth buffer a draw writes into (`glDepthRange`).
    public enum DepthRange: Equatable, Sendable {
        /// The whole buffer, 0 to 1: everything but the view weapon.
        case full

        /// The front 0.3 of the buffer, for an entity with `RF_DEPTHHACK`, so that the weapon is drawn in front
        /// of walls it pokes into (`RB_RenderDrawSurfList`, `tr_backend.c`).
        case weapon

        /// The far end alone, where the sky is drawn so that everything else is in front of it
        /// (`RB_StageIteratorSky`, `tr_sky.c`).
        case sky

        /// The near end alone, where `r_showsky` draws the sky in front of everything.
        case nearest

        /// The nearest and farthest depth, as the viewport's `znear` and `zfar`.
        public var bounds: (near: Double, far: Double) {
            switch self {
            case .full: (0, 1)
            case .weapon: (0, 0.3)
            case .sky: (1, 1)
            case .nearest: (0, 0)
            }
        }
    }

    /// The winding Metal treats as front-facing: clockwise on screen, which is Quake's front.
    ///
    /// OpenGL's default front is counter-clockwise, which is why 1.32b culls `GL_FRONT` to leave out a back
    /// side (`GL_Cull`, `tr_backend.c`). Here the front is named for what it is and the culled side follows.
    public static let frontFacing = MTLWinding.clockwise

    /// The comparison a fragment's depth must pass against the buffer's (`GL_LEQUAL`, `tr_init.c`).
    public static let depthCompare = MTLCompareFunction.lessEqual

    /// The value the depth buffer is cleared to at the start of a view: the far end (`glClearDepth`).
    public static let clearDepth = 1.0

    /// Returns the side to cull for a material's culling, as `GL_Cull` does (`tr_backend.c`).
    ///
    /// A mirror's view is reflected, which turns every winding round, so it culls the other side.
    ///
    /// ```swift
    /// Calibration.cullMode(for: .back, isMirror: false)  // .back
    /// ```
    ///
    /// - Parameters:
    ///   - culling: The material's `cull` setting.
    ///   - isMirror: Whether the view is seen in a mirror (`viewParms.isMirror`).
    /// - Returns: The cull mode to set on the encoder.
    public static func cullMode(for culling: MaterialDefinition.Culling, isMirror: Bool) -> MTLCullMode {
        switch culling {
        case .none: .none
        case .back: isMirror ? .front : .back
        case .front: isMirror ? .back : .front
        }
    }

    /// Returns the matrix that takes world points into OpenGL's eye space for a viewer (`R_RotateForViewer`,
    /// `tr_main.c`).
    ///
    /// It moves the viewer to the origin, turns the world into the viewer's axes, and then applies id's
    /// `s_flipMatrix`: forward becomes −Z, left becomes −X and up stays +Y.
    ///
    /// - Parameters:
    ///   - origin: The viewer's position in the world.
    ///   - axis: The viewer's orientation: forward, left and up.
    /// - Returns: The world-to-eye matrix.
    public static func viewMatrix(origin: Vector3, axis: Axis) -> simd_float4x4 {
        let viewer = simd_float4x4(
            rows: [
                SIMD4(axis.forward, -simd_dot(origin, axis.forward)),
                SIMD4(axis.left, -simd_dot(origin, axis.left)),
                SIMD4(axis.up, -simd_dot(origin, axis.up)),
                SIMD4(0, 0, 0, 1),
            ])
        return flip * viewer
    }

    /// Returns the matrix that takes eye-space points into Metal's clip space (`R_SetupProjection`,
    /// `tr_main.c`).
    ///
    /// The frustum is id's, symmetric about the view direction; then ``metalDepth`` maps OpenGL's −*w*…*w*
    /// depth onto Metal's 0…*w*, so the near plane is at depth 0 and the far plane at 1.
    ///
    /// - Parameters:
    ///   - fieldOfViewX: The horizontal field of view in degrees (`refdef.fov_x`).
    ///   - fieldOfViewY: The vertical field of view in degrees (`refdef.fov_y`).
    ///   - zNear: The distance to the near plane in world units (`r_znear`).
    ///   - zFar: The distance to the far plane in world units.
    /// - Returns: The eye-to-clip matrix.
    public static func projectionMatrix(
        fieldOfViewX: Float, fieldOfViewY: Float, zNear: Float, zFar: Float
    ) -> simd_float4x4 {
        let xMax = zNear * tan(fieldOfViewX * .pi / 360)
        let yMax = zNear * tan(fieldOfViewY * .pi / 360)
        let depth = zFar - zNear
        let openGL = simd_float4x4(
            rows: [
                SIMD4(zNear / xMax, 0, 0, 0),
                SIMD4(0, zNear / yMax, 0, 0),
                SIMD4(0, 0, -(zFar + zNear) / depth, -2 * zFar * zNear / depth),
                SIMD4(0, 0, -1, 0),
            ])
        return metalDepth * openGL
    }

    /// Returns the matrix that takes 2D points into Metal's clip space (`RB_SetGL2D`, `tr_backend.c`).
    ///
    /// The 2D layer is drawn in pixels with (0, 0) at the top-left corner and *y* growing downwards, as id's
    /// `glOrtho(0, width, height, 0, 0, 1)` sets it up.
    ///
    /// - Parameters:
    ///   - width: The screen's width in pixels.
    ///   - height: The screen's height in pixels.
    /// - Returns: The screen-to-clip matrix; points are drawn at depth 0.
    public static func screenMatrix(width: Float, height: Float) -> simd_float4x4 {
        let openGL = simd_float4x4(
            rows: [
                SIMD4(2 / width, 0, 0, -1),
                SIMD4(0, -2 / height, 0, 1),
                SIMD4(0, 0, -2, -1),
                SIMD4(0, 0, 0, 1),
            ])
        return metalDepth * openGL
    }

    /// Returns the viewport for a view placed where the game places it.
    ///
    /// The arguments are `refdef_t`'s `x`, `y`, `width` and `height`. The game measures `y` from the top of the screen. 1.32b turned that into OpenGL's bottom-left origin
    /// (`viewportY`, `tr_scene.c`); Metal's origin is the top-left corner already, so it is used as it is.
    ///
    /// - Parameters:
    ///   - x: The view's left edge in pixels.
    ///   - y: The view's top edge in pixels, from the top of the screen.
    ///   - width: The view's width in pixels.
    ///   - height: The view's height in pixels.
    ///   - depthRange: The span of the depth buffer the draws write into.
    /// - Returns: The viewport to set on the encoder.
    public static func viewport(
        x: Int, y: Int, width: Int, height: Int, depthRange: DepthRange = .full
    ) -> MTLViewport {
        MTLViewport(
            originX: Double(x), originY: Double(y), width: Double(width), height: Double(height),
            znear: depthRange.bounds.near, zfar: depthRange.bounds.far)
    }

    /// Copies an image into the top level of a texture, its top row first.
    ///
    /// The texture's row 0 is the image's top row, so texture coordinate *t* = 0 is the top of the image, as
    /// it was for 1.32b's uploads (`R_CreateImage`, `tr_image.c`).
    ///
    /// - Parameters:
    ///   - image: The image, red, green, blue and alpha, rows from the top.
    ///   - texture: A shared texture of the image's size in `.rgba8Unorm`.
    public static func upload(_ image: ImageData, into texture: any MTLTexture) {
        let bytesPerRow = image.width * ImageData.bytesPerPixel
        let region = MTLRegionMake2D(0, 0, image.width, image.height)
        image.pixels.withUnsafeBytes { buffer in
            if let base = buffer.baseAddress {
                unsafe texture.replace(region: region, mipmapLevel: 0, withBytes: base, bytesPerRow: bytesPerRow)
            }
        }
    }

    /// id's `s_flipMatrix` (`tr_main.c`): from Quake's view axes (looking down +X) to OpenGL's (looking down −Z).
    static let flip = simd_float4x4(
        rows: [
            SIMD4(0, -1, 0, 0),
            SIMD4(0, 0, 1, 0),
            SIMD4(-1, 0, 0, 0),
            SIMD4(0, 0, 0, 1),
        ])

    /// The matrix that maps OpenGL's clip-space depth, −*w* to *w*, onto Metal's, 0 to *w*.
    static let metalDepth = simd_float4x4(
        rows: [
            SIMD4(1, 0, 0, 0),
            SIMD4(0, 1, 0, 0),
            SIMD4(0, 0, 0.5, 0.5),
            SIMD4(0, 0, 0, 1),
        ])
}
