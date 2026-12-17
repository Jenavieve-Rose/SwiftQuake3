// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Game
import Testing

@testable import Quake3Client

/// Checks where the modules' virtual screen and views go on screens of 4:3, 16:10, 16:9 and 21:9 (design decision
/// D-9).
///
/// The cgame's own field of view maths (`CG_CalcFov`, `cg_view.c`) makes the views: the player's view at `cg_fov`
/// 90 must come out with the vertical field of view it has at 4:3, and pictures and model views keep 4:3's
/// proportions in a rectangle centred on the screen.
@Suite("Virtual screen placement")
struct VirtualScreenPlacementTests {
    /// The screens checked: their widths and heights in pixels.
    static let screens: [(width: Int32, height: Int32)] = [(1600, 1200), (1920, 1200), (2560, 1440), (3440, 1440)]

    /// Returns the view the cgame makes for a screen at `cg_fov` 90 and `cg_viewsize` 100 (`CG_CalcFov`).
    ///
    /// - Parameters:
    ///   - width: The screen's width, in pixels.
    ///   - height: The screen's height, in pixels.
    /// - Returns: The view.
    static func playerView(width: Int32, height: Int32) -> RenderView {
        var view = RenderView()
        view.width = width & ~1
        view.height = height & ~1
        view.horizontalFieldOfView = 90
        let distance = Double(view.width) / tan(Double(view.horizontalFieldOfView) / 360 * .pi)
        view.verticalFieldOfView = Float(atan2(Double(view.height), distance) * 360 / .pi)
        return view
    }

    @Test("A 4:3 screen passes everything through")
    func fourThreeUntouched() {
        let placement = VirtualScreenPlacement(width: 1600, height: 1200)
        #expect(!placement.isWide)
        #expect(placement.place(x: 12.5, width: 30) == (12.5, 30))
        let view = Self.playerView(width: 1600, height: 1200)
        #expect(placement.place(view) == view)
    }

    @Test("The player's view keeps 4:3's vertical field of view and fills the screen", arguments: screens)
    func playerViewWidens(screen: (width: Int32, height: Int32)) {
        let placement = VirtualScreenPlacement(width: screen.width, height: screen.height)
        let placed = placement.place(Self.playerView(width: screen.width, height: screen.height))
        #expect(placed.x == 0)
        #expect(placed.width == screen.width & ~1)
        // At 4:3 and cg_fov 90 the vertical field of view is 2 atan(3/4).
        #expect(abs(placed.verticalFieldOfView - 73.739_8) < 0.001)
        let aspect =
            tan(Double(placed.horizontalFieldOfView) * .pi / 360)
            / tan(Double(placed.verticalFieldOfView) * .pi / 360)
        #expect(abs(aspect - Double(placed.width) / Double(placed.height)) < 0.0001)
    }

    @Test("Pictures keep 4:3's proportions, centred", arguments: screens)
    func picturesCentred(screen: (width: Int32, height: Int32)) {
        let placement = VirtualScreenPlacement(width: screen.width, height: screen.height)
        let scale = Float(screen.width) / 640
        let whole = placement.place(x: 0, width: 640 * scale)
        let placedWidth = Float(screen.height) * 4 / 3
        #expect(abs(whole.width - placedWidth) < 0.01 || !placement.isWide)
        #expect(abs(whole.x + whole.width / 2 - Float(screen.width) / 2) < 0.01)
        // A 24 × 24 crosshair is square on the screen: its height is 24 × height / 480.
        let crosshair = placement.place(x: (320 - 12) * scale, width: 24 * scale)
        #expect(abs(crosshair.width - 24 * Float(screen.height) / 480) < 0.01)
        #expect(abs(crosshair.x + crosshair.width / 2 - Float(screen.width) / 2) < 0.01)
    }

    @Test("A model view keeps its fields of view and becomes square on the screen")
    func modelViewPlaced() {
        let placement = VirtualScreenPlacement(width: 2560, height: 1440)
        var head = RenderView()
        head.flags = VirtualScreenPlacement.noWorldModel
        head.x = Int32((185 * Float(2560) / 640).rounded())
        head.y = 1290
        head.width = Int32((48 * Float(2560) / 640).rounded())
        head.height = 144
        head.horizontalFieldOfView = 30
        head.verticalFieldOfView = 30
        let placed = placement.place(head)
        #expect(placed.width == 144)
        #expect(placed.x == 875)
        #expect(placed.y == head.y && placed.height == head.height)
        #expect(placed.horizontalFieldOfView == 30 && placed.verticalFieldOfView == 30)
    }

    @Test("A smaller player's view goes into the rectangle with 4:3's vertical field of view")
    func smallerPlayerView() {
        let placement = VirtualScreenPlacement(width: 2560, height: 1440)
        var view = Self.playerView(width: 2048, height: 1152)
        view.x = 256
        view.y = 144
        let placed = placement.place(view)
        #expect(placed.x == 512 && placed.width == 1536)
        #expect(placed.horizontalFieldOfView == 90)
        #expect(abs(placed.verticalFieldOfView - 73.739_8) < 0.001)
    }
}
