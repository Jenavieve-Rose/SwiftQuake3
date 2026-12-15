// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws one frame: reads snapshots, predicts the player, sets up the view, adds every entity and
    /// effect, places the listener and draws the 3D view and the 2D screen (`CG_DrawActiveFrame`, `cg_view.c`).
    ///
    /// ```swift
    /// try drawFrame(serverTime: time, stereoView: 0, isDemoPlayback: false)
    /// ```
    ///
    /// - Parameters:
    ///   - serverTime: The server time to draw.
    ///   - stereoView: Which eye: 0 for both, 1 for the left, 2 for the right (`stereoFrame_t`).
    ///   - isDemoPlayback: A Boolean value that indicates whether a demo is playing.
    /// - Throws: `EngineError` from any stage.
    mutating func drawFrame(serverTime: Int32, stereoView: Int32, isDemoPlayback: Bool) throws(EngineError) {
        view.time = serverTime
        view.isDemoPlayback = isDemoPlayback
        try updateVariables()
        if !view.infoScreenText.isEmpty {
            drawInformation()
            return
        }
        services.clearLoopingSounds(killingAll: false)
        services.clearScene()
        try processSnapshots()
        guard let snapshot = view.snapshot, snapshot.flags & Self.notActiveFlag == 0 else {
            drawInformation()
            return
        }
        services.setUserCommandValue(weapon: view.weaponSelect, sensitivity: view.zoomSensitivity)
        view.clientFrame += 1
        try predictPlayerState()
        view.isRenderingThirdPerson = variable(.thirdPerson).integer != 0 || snapshot.player[.health] <= 0
        let isUnderwater = try calculateViewValues()
        if !view.isRenderingThirdPerson { damageBlendBlob() }
        if !view.isHyperspace {
            try addPacketEntities()
            addMarks()
            addParticles()
            try addLocalEntities()
        }
        try addViewWeapon()
        playBufferedSounds()
        if view.testModelEntity.model != 0 { addTestModel() }
        view.renderView.time = view.time
        view.renderView.areaMask = snapshot.areaMask
        powerupTimerSounds()
        services.respatialize(
            entity: snapshot.player.clientNumber, origin: view.renderView.origin, axis: view.renderView.axis,
            isUnderwater: isUnderwater)
        if stereoView != Self.rightEye {
            view.frameTime = max(view.time - view.oldTime, 0)
            view.oldTime = view.time
            addLagometerFrameInformation()
        }
        try fadeTimeScale()
        try drawActive(stereoView: stereoView)
        if variable(.statistics).integer != 0 { print("cg.clientFrame:%i\n", .integer(view.clientFrame)) }
    }

    /// Moves `timescale` toward `cg_timescaleFadeEnd` at `cg_timescaleFadeSpeed` a second
    /// (the end of `CG_DrawActiveFrame`).
    ///
    /// - Throws: `EngineError` when the variable can't be set.
    private mutating func fadeTimeScale() throws(EngineError) {
        let end = variable(.timeScaleFadeEnd).value
        let speed = variable(.timeScaleFadeSpeed).value
        var scale = variable(.timeScale).value
        if scale == end { return }
        let step = speed * Float(view.frameTime) / 1000
        if scale < end {
            scale = min(scale + step, end)
        } else {
            scale = max(scale - step, end)
        }
        settings[ClientGameSetting.timeScale.rawValue].value = scale
        if speed != 0 { try services.setVariable("timescale", to: QVMFormat.format("%f", arguments: [.float(scale)])) }
    }

    /// Draws a splash of blood across the view after a hurt (`CG_DamageBlendBlob`, `cg_view.c`).
    private func damageBlendBlob() {
        if screen.damageValue == 0 { return }
        let elapsed = Int32(truncating: Float(view.time) - screen.damageTime)
        if elapsed <= 0 || elapsed >= Self.damageTime { return }
        let axis = view.renderView.axis
        var blob = RenderEntity()
        blob.type = RenderEntityKind.sprite.rawValue
        blob.effects = RenderFlags.firstPerson
        blob.origin = ClientMath.multiplyAdd(view.renderView.origin, 8, axis.forward)
        blob.origin = ClientMath.multiplyAdd(blob.origin, screen.damageX * -8, axis.left)
        blob.origin = ClientMath.multiplyAdd(blob.origin, screen.damageY * 8, axis.up)
        blob.radius = screen.damageValue * 3
        blob.customShader = level.media.shaders.viewBloodShader
        blob.shaderColour = SIMD4(
            255, 255, 255, RenderEntity.colourByte(200 * (1 - Float(elapsed) / Float(Self.damageTime))))
        services.addEntity(blob)
    }

    /// Plays the warning sound each second of a powerup's last five (`CG_PowerupTimerSounds`, `cg_view.c`).
    private func powerupTimerSounds() {
        guard let player = view.snapshot?.player else { return }
        for index in 0..<Self.powerupCount {
            let end = player.powerups[index]
            if end <= view.time || end - view.time >= Self.powerupBlinks * Self.powerupBlinkTime { continue }
            if (end - view.time) / Self.powerupBlinkTime != (end - view.oldTime) / Self.powerupBlinkTime {
                services.startSound(
                    level.media.sounds.wearOffSound, at: nil, entity: player.clientNumber,
                    channel: SoundChannel.item.rawValue)
            }
        }
    }

    /// Queues an announcer's line, dropping the oldest when the queue is full (`CG_AddBufferedSound`).
    ///
    /// - Parameter sound: The sound; 0 does nothing.
    mutating func addBufferedSound(_ sound: Int32) {
        if sound == 0 { return }
        screen.soundBuffer[Int(screen.soundBufferIn)] = sound
        screen.soundBufferIn = (screen.soundBufferIn + 1) % Int32(ClientGameScreen.soundBufferSize)
        if screen.soundBufferIn == screen.soundBufferOut { screen.soundBufferOut += 1 }
    }

    /// Plays the next queued announcer's line, at most one every 750 milliseconds
    /// (`CG_PlayBufferedSounds`, `cg_view.c`).
    ///
    /// When the queue overflows id moves the read position one past the last slot. There it reads
    /// `voiceChatTime`, which baseq3 never sets, so the queue plays nothing more for the rest of the level;
    /// the port stops the same way.
    private mutating func playBufferedSounds() {
        if screen.soundTime >= view.time { return }
        let out = Int(screen.soundBufferOut)
        guard screen.soundBufferOut != screen.soundBufferIn, screen.soundBuffer.indices.contains(out),
            screen.soundBuffer[out] != 0
        else { return }
        services.startLocalSound(screen.soundBuffer[out], channel: SoundChannel.announcer.rawValue)
        screen.soundBuffer[out] = 0
        screen.soundBufferOut = (screen.soundBufferOut + 1) % Int32(ClientGameScreen.soundBufferSize)
        screen.soundTime = view.time + 750
    }

    /// The number of powerup timers in a player state (`MAX_POWERUPS`).
    static let powerupCount = 16

    /// How many warning sounds play before a powerup runs out (`POWERUP_BLINKS`).
    static let powerupBlinks: Int32 = 5

    /// The time between the warnings, in milliseconds (`POWERUP_BLINK_TIME`).
    static let powerupBlinkTime: Int32 = 1000

    /// The right eye's frame of a stereo view (`STEREO_RIGHT`).
    static let rightEye: Int32 = 2
}
