// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Game

/// Where the modules' 640 × 480 virtual screen goes on a screen wider than 4:3 (design decision D-9).
///
/// The cgame and the user interface draw for a 4:3 screen: they scale their 640 × 480 coordinates to the real
/// screen's width and height (`CG_AdjustFrom640`), which stretches every picture sideways on a wide screen. The
/// client undoes that on the way to the renderer, without the modules knowing: their pictures go into the largest
/// 4:3 rectangle in the middle of the screen, at 4:3's proportions, and the sides are left to the world.
///
/// Views of the scene are placed by kind:
///
/// - A view of the world as wide as the screen, the player's view, stays as wide, and its fields of view are
///   widened so that the vertical one is what the cgame would give on a 4:3 screen. The world and the gun then
///   look as they do at 4:3, with more of the world seen at the sides.
/// - A narrower view of the world, from a `cg_viewsize` under 100, goes into the 4:3 rectangle as a picture
///   would, with the vertical field of view it would have at 4:3.
/// - A view with no world, a model in the 2D interface such as the status bar's head, goes into the 4:3
///   rectangle as a picture would, with its fields of view unchanged.
///
/// On a screen of 4:3 or narrower everything passes through untouched, as in id's client.
///
/// ```swift
/// let placement = VirtualScreenPlacement(width: 2560, height: 1440)
/// let picture = placement.place(x: 0, width: 2560)  // (320.0, 1920.0)
/// renderer.renderScene(placement.place(view))
/// ```
struct VirtualScreenPlacement: Equatable, Sendable {
    /// The `RDF_NOWORLDMODEL` flag of a view (`tr_types.h`): the view draws only its own models.
    static let noWorldModel: Int32 = 1

    /// The screen's width, in pixels.
    let screenWidth: Int32

    /// The ratio of the 4:3 rectangle's width to the screen's: 1 on a screen of 4:3 or narrower.
    let horizontalScale: Float

    /// The 4:3 rectangle's left edge, in pixels: 0 on a screen of 4:3 or narrower.
    let left: Float

    /// A Boolean value that indicates whether the screen is wider than 4:3, so that anything is moved.
    var isWide: Bool { horizontalScale < 1 }

    /// Creates the placement for a screen.
    ///
    /// - Parameters:
    ///   - width: The screen's width, in pixels.
    ///   - height: The screen's height, in pixels.
    init(width: Int32, height: Int32) {
        screenWidth = width
        guard width > 0, height > 0, Int64(width) * 3 > Int64(height) * 4 else {
            horizontalScale = 1
            left = 0
            return
        }
        let placedWidth = Float(height) * 4 / 3
        horizontalScale = placedWidth / Float(width)
        left = (Float(width) - placedWidth) / 2
    }

    /// Returns a module's picture moved sideways into the 4:3 rectangle.
    ///
    /// Its top and height don't change: the rectangle is as tall as the screen.
    ///
    /// ```swift
    /// VirtualScreenPlacement(width: 2560, height: 1440).place(x: 1280, width: 64)  // (1280.0, 48.0)
    /// ```
    ///
    /// - Parameters:
    ///   - x: The picture's left, in pixels, as the module scaled it to the whole screen.
    ///   - width: Its width, in pixels, as the module scaled it.
    /// - Returns: The picture's left and width in the rectangle, in pixels.
    func place(x: Float, width: Float) -> (x: Float, width: Float) {
        guard isWide else { return (x, width) }
        return (left + x * horizontalScale, width * horizontalScale)
    }

    /// Returns a module's view of the scene placed and with its fields of view adjusted, as the type's
    /// discussion describes.
    ///
    /// The fields of view change through their half-angles' tangents, so that the cgame's own changes to them,
    /// such as zoom and the wobble under water, carry through.
    ///
    /// - Parameter view: The view as the module made it.
    /// - Returns: The view to draw.
    func place(_ view: RenderView) -> RenderView {
        guard isWide else { return view }
        var placed = view
        let hasWorld = view.flags & Self.noWorldModel == 0
        // CG_CalcVrect makes a full view's width even, so an odd screen's full view is one pixel short.
        if hasWorld, view.x == 0, view.width >= screenWidth - 1 {
            placed.horizontalFieldOfView = Self.widen(view.horizontalFieldOfView, by: 1 / horizontalScale)
            placed.verticalFieldOfView = Self.widen(view.verticalFieldOfView, by: 1 / horizontalScale)
            return placed
        }
        let box = place(x: Float(view.x), width: Float(view.width))
        placed.x = Int32(box.x.rounded())
        placed.width = Int32(box.width.rounded())
        if hasWorld { placed.verticalFieldOfView = Self.widen(view.verticalFieldOfView, by: 1 / horizontalScale) }
        return placed
    }

    /// Returns a field of view whose half-angle's tangent is `factor` times that of `degrees`.
    ///
    /// ```swift
    /// VirtualScreenPlacement.widen(73.739795, by: 4 / 3)  // 90, near enough
    /// ```
    ///
    /// - Parameters:
    ///   - degrees: The field of view, in degrees.
    ///   - factor: How much wider the view's edge is, at the same distance from the eye.
    /// - Returns: The new field of view, in degrees.
    static func widen(_ degrees: Float, by factor: Float) -> Float {
        let halfAngle = Double(degrees) * .pi / 360
        return Float(atan(tan(halfAngle) * Double(factor)) * 360 / .pi)
    }
}

extension GameClient {
    /// The placement of the modules' virtual screen on the current screen.
    var virtualScreenPlacement: VirtualScreenPlacement {
        VirtualScreenPlacement(width: configuration.width, height: configuration.height)
    }

    /// Draws a picture for the cgame or the user interface (`trap_R_DrawStretchPic`), placed in the 4:3
    /// rectangle of a wide screen (``VirtualScreenPlacement``).
    ///
    /// The client's own drawing, such as the console, goes straight to the renderer instead.
    ///
    /// - Parameters:
    ///   - x: The picture's left, in pixels, as the module scaled it to the whole screen.
    ///   - y: Its top, in pixels.
    ///   - width: Its width, in pixels.
    ///   - height: Its height, in pixels.
    ///   - textureCoordinates: The image's part: left, top, right and bottom texture coordinates.
    ///   - shader: The shader.
    func drawModulePicture(
        x: Float, y: Float, width: Float, height: Float, textureCoordinates: SIMD4<Float>, shader: Int32
    ) {
        let placed = virtualScreenPlacement.place(x: x, width: width)
        renderer.drawStretchPicture(
            x: placed.x, y: y, width: placed.width, height: height, textureCoordinates: textureCoordinates,
            shader: shader)
    }

    /// Draws a view of the scene for the cgame or the user interface (`trap_R_RenderScene`), placed and widened
    /// for a wide screen (``VirtualScreenPlacement``).
    ///
    /// - Parameter view: The view as the module made it.
    func renderModuleScene(_ view: RenderView) {
        renderer.renderScene(virtualScreenPlacement.place(view))
    }
}
