// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Shows a model 100 units in front of the view, facing it: `testmodel <name> [backlerp]`
    /// (`CG_TestModel_f`, `cg_view.c`).
    mutating func testModel() {
        view.testModelEntity = RenderEntity()
        if services.argumentCount < 2 { return }
        view.testModelName = Self.limited(argument(1), to: Self.pathCapacity)
        view.testModelEntity.model = services.registerModel(view.testModelName)
        if services.argumentCount == 3 {
            view.testModelEntity.backLerp = argument(2).bytecodeFloat
            view.testModelEntity.frame = 1
            view.testModelEntity.oldFrame = 0
        }
        if view.testModelEntity.model == 0 {
            print("Can't register model\n")
            return
        }
        view.testModelEntity.origin = ClientMath.multiplyAdd(
            view.renderView.origin, 100, view.renderView.axis.forward)
        view.testModelEntity.axis = ClientMath.axis(of: Vector3(0, 180 + view.renderViewAngles.y, 0))
        view.isTestGun = false
    }

    /// Shows a model where the view weapon is drawn: `testgun <name>` (`CG_TestGun_f`, `cg_view.c`).
    mutating func testGun() {
        testModel()
        view.isTestGun = true
        view.testModelEntity.effects = RenderFlags.minimumLight | RenderFlags.depthHack | RenderFlags.firstPerson
    }

    /// Shows the test model's next frame (`CG_TestModelNextFrame_f`, `cg_view.c`).
    mutating func nextTestModelFrame() {
        view.testModelEntity.frame += 1
        print("frame %i\n", .integer(view.testModelEntity.frame))
    }

    /// Shows the test model's previous frame, stopping at 0 (`CG_TestModelPrevFrame_f`, `cg_view.c`).
    mutating func previousTestModelFrame() {
        view.testModelEntity.frame = max(view.testModelEntity.frame - 1, 0)
        print("frame %i\n", .integer(view.testModelEntity.frame))
    }

    /// Shows the test model's next skin (`CG_TestModelNextSkin_f`, `cg_view.c`).
    mutating func nextTestModelSkin() {
        view.testModelEntity.skinNumber += 1
        print("skin %i\n", .integer(view.testModelEntity.skinNumber))
    }

    /// Shows the test model's previous skin, stopping at 0 (`CG_TestModelPrevSkin_f`, `cg_view.c`).
    mutating func previousTestModelSkin() {
        view.testModelEntity.skinNumber = max(view.testModelEntity.skinNumber - 1, 0)
        print("skin %i\n", .integer(view.testModelEntity.skinNumber))
    }

    /// Adds the test model to the scene, following the view as a gun with `testgun`
    /// (`CG_AddTestModel`, `cg_view.c`).
    mutating func addTestModel() {
        view.testModelEntity.model = services.registerModel(view.testModelName)
        if view.testModelEntity.model == 0 {
            print("Can't register model\n")
            return
        }
        if view.isTestGun {
            let axis = view.renderView.axis
            view.testModelEntity.origin = view.renderView.origin
            view.testModelEntity.axis = axis
            let gunX = variable(.gunX).value
            let gunY = variable(.gunY).value
            let gunZ = variable(.gunZ).value
            for index in 0..<3 {
                view.testModelEntity.origin[index] += axis.forward[index] * gunX
                view.testModelEntity.origin[index] += axis.left[index] * gunY
                view.testModelEntity.origin[index] += axis.up[index] * gunZ
            }
        }
        services.addEntity(view.testModelEntity)
    }

    /// Starts zooming in while the zoom key is held (`CG_ZoomDown_f`, `cg_view.c`).
    mutating func zoomDown() {
        if view.isZoomed { return }
        view.isZoomed = true
        view.zoomTime = view.time
    }

    /// Zooms back out when the zoom key is let go (`CG_ZoomUp_f`, `cg_view.c`).
    mutating func zoomUp() {
        if !view.isZoomed { return }
        view.isZoomed = false
        view.zoomTime = view.time
    }
}
