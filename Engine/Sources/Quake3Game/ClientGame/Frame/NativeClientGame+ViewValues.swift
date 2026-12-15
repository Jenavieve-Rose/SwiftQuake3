// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Sets up the view for this frame from the predicted player: its rectangle, eye, angles and field of
    /// view (`CG_CalcViewValues`, `cg_view.c`).
    ///
    /// ```swift
    /// let isUnderwater = try calculateViewValues()
    /// ```
    ///
    /// - Returns: Whether the eye is in a liquid, for the sound system.
    /// - Throws: `EngineError` when a trace or the variable update fails.
    mutating func calculateViewValues() throws(EngineError) -> Bool {
        view.renderView = RenderView()
        try calculateViewRectangle()
        let player = view.predictedPlayerState
        if player.movementType == MovementType.intermission.rawValue {
            view.renderView.origin = player.origin
            view.renderViewAngles = player.viewAngles
            view.renderView.axis = ClientMath.axis(of: view.renderViewAngles)
            return try calculateFieldOfView()
        }
        view.bobCycle = (player.bobCycle & 128) >> 7
        view.bobFractionSine = abs(GameMath.sine(Float(player.bobCycle & 127) / 127 * GameMath.pi))
        let velocity = player.velocity
        view.horizontalSpeed = (velocity.x * velocity.x + velocity.y * velocity.y).squareRoot()
        view.renderView.origin = player.origin
        view.renderViewAngles = player.viewAngles
        if variable(.cameraOrbit).integer != 0, view.time > view.nextOrbitTime {
            view.nextOrbitTime = view.time + variable(.cameraOrbitDelay).integer
            // id changes only its own copy of the variable, until the engine's next change replaces it.
            settings[ClientGameSetting.thirdPersonAngle.rawValue].value += variable(.cameraOrbit).value
        }
        let decay = variable(.errorDecay).value
        if decay > 0 {
            let elapsed = view.time - view.predictedErrorTime
            let fraction = (decay - Float(elapsed)) / decay
            if fraction > 0, fraction < 1 {
                view.renderView.origin = ClientMath.multiplyAdd(view.renderView.origin, fraction, view.predictedError)
            } else {
                view.predictedErrorTime = 0
            }
        }
        if view.isRenderingThirdPerson {
            try offsetThirdPersonView()
        } else {
            offsetFirstPersonView()
        }
        view.renderView.axis = ClientMath.axis(of: view.renderViewAngles)
        if view.isHyperspace { view.renderView.flags |= RenderViewFlags.noWorldModel | RenderViewFlags.hyperspace }
        return try calculateFieldOfView()
    }

    /// Sets the view's rectangle on the screen from `cg_viewsize`, clamping it to 30–100 per cent
    /// (`CG_CalcVrect`, `cg_view.c`).
    ///
    /// - Throws: `EngineError` when the clamped value can't be stored.
    private mutating func calculateViewRectangle() throws(EngineError) {
        var size: Int32
        if view.snapshot?.player.movementType == MovementType.intermission.rawValue {
            size = 100
        } else {
            size = variable(.viewSize).integer
            if size < 30 {
                try services.setVariable("cg_viewsize", to: "30")
                size = 30
            } else if size > 100 {
                try services.setVariable("cg_viewsize", to: "100")
                size = 100
            }
        }
        let screenSize = level.screenSize
        view.renderView.width = (screenSize.width * size / 100) & ~1
        view.renderView.height = (screenSize.height * size / 100) & ~1
        view.renderView.x = (screenSize.width - view.renderView.width) / 2
        view.renderView.y = (screenSize.height - view.renderView.height) / 2
    }

    /// Moves the eye behind the player, looking at a point ahead of them, without passing through walls
    /// (`CG_OffsetThirdPersonView`, `cg_view.c`).
    ///
    /// - Throws: `EngineError` when a trace fails.
    private mutating func offsetThirdPersonView() throws(EngineError) {
        let player = view.predictedPlayerState
        view.renderView.origin.z += Float(player.viewHeight)
        var focusAngles = view.renderViewAngles
        if player[.health] <= 0 {
            focusAngles.y = Float(player[.deadYaw])
            view.renderViewAngles.y = Float(player[.deadYaw])
        }
        if focusAngles.x > 45 { focusAngles.x = 45 }
        var focusPoint = ClientMath.multiplyAdd(
            view.renderView.origin, Self.focusDistance, GameMath.directions(of: focusAngles).forward)
        var eye = view.renderView.origin
        eye.z += 8
        view.renderViewAngles.x *= 0.5
        let directions = GameMath.directions(of: view.renderViewAngles)
        let angle = variable(.thirdPersonAngle).value
        let range = variable(.thirdPersonRange).value
        let forwardScale = GameMath.cosine(angle / 180 * GameMath.pi)
        let sideScale = GameMath.sine(angle / 180 * GameMath.pi)
        eye = ClientMath.multiplyAdd(eye, -range * forwardScale, directions.forward)
        eye = ClientMath.multiplyAdd(eye, -range * sideScale, directions.right)
        if variable(.cameraMode).integer == 0 {
            let box = Bounds(minimum: Vector3(-4, -4, -4), maximum: Vector3(4, 4, 4))
            var trace = try clientTrace(
                from: view.renderView.origin, to: eye, box: box, skipping: player.clientNumber, mask: .solid)
            if trace.fraction != 1 {
                eye = trace.endPosition
                eye.z += (1 - trace.fraction) * 32
                trace = try clientTrace(
                    from: view.renderView.origin, to: eye, box: box, skipping: player.clientNumber, mask: .solid)
                eye = trace.endPosition
            }
        }
        view.renderView.origin = eye
        focusPoint -= view.renderView.origin
        var focusDistance = (focusPoint.x * focusPoint.x + focusPoint.y * focusPoint.y).squareRoot()
        if focusDistance < 1 { focusDistance = 1 }
        view.renderViewAngles.x = Float(-180 / Double.pi) * GameMath.arcTangent(focusPoint.z, focusDistance)
        view.renderViewAngles.y -= angle
    }

    /// Lowers the eye while a stair step is smoothed out (`CG_StepOffset`, `cg_view.c`).
    private mutating func stepOffset() {
        let elapsed = view.time - view.stepTime
        if elapsed < Self.stepTime {
            view.renderView.origin.z -= view.stepChange * Float(Self.stepTime - elapsed) / Float(Self.stepTime)
        }
    }

    /// Moves and tilts the first-person eye: death, damage kicks, running, bobbing, ducking, landing and
    /// steps (`CG_OffsetFirstPersonView`, `cg_view.c`).
    private mutating func offsetFirstPersonView() {
        guard let snapshot = view.snapshot?.player,
            snapshot.movementType != MovementType.intermission.rawValue
        else { return }
        let player = view.predictedPlayerState
        if snapshot[.health] <= 0 {
            view.renderViewAngles = Vector3(-15, Float(snapshot[.deadYaw]), 40)
            view.renderView.origin.z += Float(player.viewHeight)
            return
        }
        var angles = view.renderViewAngles + view.kickAngles
        if screen.damageTime != 0 {
            var ratio = Float(view.time) - screen.damageTime
            if ratio < Float(Self.damageDeflectTime) {
                ratio /= Float(Self.damageDeflectTime)
                angles.x += ratio * view.damageKickPitch
                angles.z += ratio * view.damageKickRoll
            } else {
                ratio = 1 - (ratio - Float(Self.damageDeflectTime)) / Float(Self.damageReturnTime)
                if ratio > 0 {
                    angles.x += ratio * view.damageKickPitch
                    angles.z += ratio * view.damageKickRoll
                }
            }
        }
        let viewAxis = view.renderView.axis
        angles.x += player.velocity.dot(viewAxis.forward) * variable(.runPitch).value
        angles.z -= player.velocity.dot(viewAxis.left) * variable(.runRoll).value
        let speed = view.horizontalSpeed > 200 ? view.horizontalSpeed : 200
        let isDucked = player.flags.contains(.ducked)
        var delta = view.bobFractionSine * variable(.bobPitch).value * speed
        if isDucked { delta *= 3 }
        angles.x += delta
        delta = view.bobFractionSine * variable(.bobRoll).value * speed
        if isDucked { delta *= 3 }
        if view.bobCycle & 1 != 0 { delta = -delta }
        angles.z += delta
        view.renderViewAngles = angles
        view.renderView.origin.z += Float(player.viewHeight)
        let duckElapsed = view.time - view.duckTime
        if duckElapsed < Self.duckTime {
            view.renderView.origin.z -= view.duckChange * Float(Self.duckTime - duckElapsed) / Float(Self.duckTime)
        }
        view.renderView.origin.z += min(view.bobFractionSine * view.horizontalSpeed * variable(.bobUp).value, 6)
        var landed = Float(view.time - view.landTime)
        if landed < Float(Self.landDeflectTime) {
            view.renderView.origin.z += view.landChange * (landed / Float(Self.landDeflectTime))
        } else if landed < Float(Self.landDeflectTime + Self.landReturnTime) {
            landed -= Float(Self.landDeflectTime)
            view.renderView.origin.z += view.landChange * (1 - landed / Float(Self.landReturnTime))
        }
        stepOffset()
        view.renderView.origin += view.kickOrigin
    }

    /// Sets the view's fields of view from `cg_fov`, zoom and the screen's shape, waving them under water
    /// (`CG_CalcFov`, `cg_view.c`).
    ///
    /// - Returns: Whether the eye is in a liquid.
    /// - Throws: `EngineError` when no map is loaded.
    private mutating func calculateFieldOfView() throws(EngineError) -> Bool {
        var horizontal: Float
        if view.predictedPlayerState.movementType == MovementType.intermission.rawValue {
            horizontal = 90
        } else {
            horizontal =
                level.deathmatchFlags & Self.fixedFieldOfViewFlag != 0
                ? 90 : min(max(variable(.fieldOfView).value, 1), 160)
            let zoomed = min(max(variable(.zoomFieldOfView).value, 1), 160)
            let fraction = Float(view.time - view.zoomTime) / Float(Self.zoomTime)
            if view.isZoomed {
                horizontal = fraction > 1 ? zoomed : horizontal + fraction * (zoomed - horizontal)
            } else if fraction <= 1 {
                horizontal = zoomed + fraction * (horizontal - zoomed)
            }
        }
        let distance = Float(view.renderView.width) / GameMath.tangent(horizontal / 360 * GameMath.pi)
        var vertical = GameMath.arcTangent(Float(view.renderView.height), distance)
        vertical = vertical * 360 / GameMath.pi
        let contents = try pointContents(at: view.renderView.origin, skipping: -1)
        let isUnderwater = !contents.isDisjoint(with: [.water, .slime, .lava])
        if isUnderwater {
            let phase = Float(view.time) / 1000 * Self.waveFrequency * GameMath.pi * 2
            let wave = Self.waveAmplitude * GameMath.sine(phase)
            horizontal += wave
            vertical -= wave
        }
        view.renderView.horizontalFieldOfView = horizontal
        view.renderView.verticalFieldOfView = vertical
        view.zoomSensitivity = view.isZoomed ? view.renderView.verticalFieldOfView / 75 : 1
        return isUnderwater
    }

    /// How far ahead the third-person camera looks (`FOCUS_DISTANCE`).
    static let focusDistance: Float = 512

    /// How long a damage kick takes to tilt the view, in milliseconds (`DAMAGE_DEFLECT_TIME`).
    static let damageDeflectTime: Int32 = 100

    /// How long the view takes to come back from a damage kick, in milliseconds (`DAMAGE_RETURN_TIME`).
    static let damageReturnTime: Int32 = 400

    /// How long the view takes to drop for a duck, in milliseconds (`DUCK_TIME`).
    static let duckTime: Int32 = 100

    /// How long the zoom takes, in milliseconds (`ZOOM_TIME`).
    static let zoomTime: Int32 = 150

    /// The field-of-view wave under water, in degrees (`WAVE_AMPLITUDE`).
    static let waveAmplitude: Float = 1

    /// The waves a second under water (`WAVE_FREQUENCY`).
    static let waveFrequency: Float = 0.4

    /// The `dmflags` bit that holds the field of view at 90 degrees (`DF_FIXED_FOV`).
    static let fixedFieldOfViewFlag: Int32 = 16
}
