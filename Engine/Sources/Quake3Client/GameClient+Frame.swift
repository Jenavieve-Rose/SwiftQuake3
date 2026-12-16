// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation

extension GameClient {
    /// How far the server's clock may drift from the client's before the client takes it as it is
    /// (`RESET_TIME`, `cl_cgame.c`).
    static let resetTime: Int32 = 500

    /// The flag of a snapshot taken while the client isn't yet in the game (`SNAPFLAG_NOT_ACTIVE`, `qcommon.h`).
    static let notActiveFlag: Int32 = 2

    /// Runs one frame of the client: user information, time-outs, commands, resends, the cgame's clock, the
    /// screen, the sound and the console (`CL_Frame`, `cl_main.c`).
    ///
    /// Run the command buffer before, as `Com_Frame` does. An error that stops the level is thrown: pass it to
    /// ``recover(from:)``.
    ///
    /// ```swift
    /// try client.executeCommandBuffer()
    /// try client.runFrame(milliseconds: 50)
    /// ```
    ///
    /// - Parameter milliseconds: The frame's length.
    /// - Throws: `EngineError` when the level or the game stops.
    public func runFrame(milliseconds: Int32) throws(EngineError) {
        if state == .disconnected, !keyCatchers.contains(.userInterface), !isServerRunning {
            sound.stopAllSounds()
            try callUserInterface(.setActiveMenu, UserInterfaceMenu.main.rawValue)
        }
        var milliseconds = milliseconds
        let aviRate = variables.integer("cl_avidemo")
        if aviRate != 0, milliseconds != 0 {
            let scaled = Float(1000 / aviRate) * variables.number("timescale")
            milliseconds = max(Int32(truncatingLikeX86: Double(scaled)), 1)
        }
        realFrameTime = milliseconds
        frameTime = milliseconds
        realTime &+= frameTime
        try checkUserInformation()
        try checkTimeout()
        try sendCommand()
        try resendConnection()
        try setClientGameTime()
        try updateScreen()
        sound.update()
        try runScreenCinematic()
        console.run(
            isOpen: keyCatchers.contains(.console), speed: variables.number("scr_conspeed"), frameTime: realFrameTime)
        frameCount += 1
    }

    /// Sends the player's information again when a variable of it changed (`CL_CheckUserinfo`).
    ///
    /// - Throws: `EngineError` when the reliable commands overflow.
    private func checkUserInformation() throws(EngineError) {
        guard state >= .challenging, variables.integer("cl_paused") == 0 else { return }
        guard variables.modifiedFlags.contains(.userInfo) else { return }
        variables.modifiedFlags.remove(.userInfo)
        try addReliableCommand("userinfo \"\(variables.infoString(of: .userInfo, size: .standard).text)\"")
    }

    /// Disconnects when the server has been silent for `cl_timeout` seconds, five frames running
    /// (`CL_CheckTimeout`).
    ///
    /// - Throws: `EngineError` when the modules fail while the client disconnects.
    private func checkTimeout() throws(EngineError) {
        let isPaused = variables.integer("cl_paused") != 0 && variables.integer("sv_paused") != 0
        let silence = Float(realTime &- connection.lastPacketTime)
        if !isPaused, state >= .connected, state != .cinematic, silence > variables.number("cl_timeout") * 1000 {
            level.timeoutCount += 1
            if level.timeoutCount > 5 {
                print("\nServer connection timed out.\n")
                try disconnect(showingMainMenu: true)
            }
        } else {
            level.timeoutCount = 0
        }
    }

    /// Moves the clock the cgame sees on, reads a demo's messages up to it, and enters the game at the first
    /// snapshot (`CL_SetCGameTime`, `cl_cgame.c`).
    ///
    /// - Throws: `EngineError.drop(_:)` when the snapshots go wrong or a demo is damaged.
    func setClientGameTime() throws(EngineError) {
        if state != .active {
            guard state == .primed else { return }
            if connection.isPlayingDemo {
                guard connection.isFirstDemoFrameSkipped else {
                    connection.isFirstDemoFrameSkipped = true
                    return
                }
                try readDemoMessage()
            }
            if level.hasNewSnapshots {
                level.hasNewSnapshots = false
                firstSnapshot()
            }
            guard state == .active else { return }
        }
        guard level.snapshot.isValid else { throw .drop("CL_SetCGameTime: !cl.snap.valid") }
        if variables.integer("sv_paused") != 0, variables.integer("cl_paused") != 0, isServerRunning { return }
        guard level.snapshot.serverTime >= level.oldFrameServerTime else {
            throw .drop("cl.snap.serverTime < cl.oldFrameServerTime")
        }
        level.oldFrameServerTime = level.snapshot.serverTime
        if !(connection.isPlayingDemo && variables.integer("cl_freezeDemo") != 0) {
            let nudge = max(-30, min(30, variables.integer("cl_timeNudge")))
            level.serverTime = realTime &+ level.serverTimeDelta &- nudge
            if level.serverTime < level.oldServerTime { level.serverTime = level.oldServerTime }
            level.oldServerTime = level.serverTime
            if realTime &+ level.serverTimeDelta >= level.snapshot.serverTime &- 5 { level.extrapolatedSnapshot = true }
        }
        if level.hasNewSnapshots { adjustTimeDelta() }
        guard connection.isPlayingDemo else { return }
        if variables.integer("timedemo") != 0 {
            if connection.timeDemoStart == 0 { connection.timeDemoStart = environment.milliseconds() }
            connection.timeDemoFrames &+= 1
            level.serverTime = connection.timeDemoBaseTime &+ connection.timeDemoFrames &* 50
        }
        while level.serverTime >= level.snapshot.serverTime {
            try readDemoMessage()
            guard state == .active else { return }
        }
    }

    /// Enters the game at the first snapshot that has the player in it (`CL_FirstSnapshot`).
    private func firstSnapshot() {
        guard level.snapshot.flags & Self.notActiveFlag == 0 else { return }
        state = .active
        level.serverTimeDelta = level.snapshot.serverTime &- realTime
        level.oldServerTime = level.snapshot.serverTime
        connection.timeDemoBaseTime = level.snapshot.serverTime
        let action = variables.string("activeAction")
        if !action.isEmpty {
            shell.addCommandText(action)
            try? setVariable("activeAction", to: "")
        }
    }

    /// Moves the difference between the server's clock and the client's toward the newest snapshot's
    /// (`CL_AdjustTimeDelta`).
    private func adjustTimeDelta() {
        level.hasNewSnapshots = false
        guard !connection.isPlayingDemo else { return }
        let isShowing = variables.integer("cl_showTimeDelta") != 0
        let newDelta = level.snapshot.serverTime &- realTime
        let change = abs(newDelta &- level.serverTimeDelta)
        if change > Self.resetTime {
            level.serverTimeDelta = newDelta
            level.oldServerTime = level.snapshot.serverTime
            level.serverTime = level.snapshot.serverTime
            if isShowing { print("<RESET> ") }
        } else if change > 100 {
            if isShowing { print("<FAST> ") }
            level.serverTimeDelta = (level.serverTimeDelta &+ newDelta) >> 1
        } else {
            let scale = variables.number("timescale")
            if scale == 0 || scale == 1 {
                if level.extrapolatedSnapshot {
                    level.extrapolatedSnapshot = false
                    level.serverTimeDelta &-= 2
                } else {
                    level.serverTimeDelta &+= 1
                }
            }
        }
        if isShowing { print("\(level.serverTimeDelta) ") }
    }
}
