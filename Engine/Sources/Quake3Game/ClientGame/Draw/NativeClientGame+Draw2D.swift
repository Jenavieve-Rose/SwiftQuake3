// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws the 3D view for one eye, then the 2D screen over it; a tournament spectator between matches
    /// sees only the full-screen scoreboard (`CG_DrawActive`, `cg_draw.c`).
    ///
    /// ```swift
    /// try drawActive(stereoView: 0)
    /// ```
    ///
    /// - Parameter stereoView: Which eye: 0 for both, 1 for the left, 2 for the right (`stereoFrame_t`).
    /// - Throws: `EngineError.drop(_:)` for an unknown eye, or an error from the scoreboard.
    mutating func drawActive(stereoView: Int32) throws(EngineError) {
        guard let player = view.snapshot?.player else {
            drawInformation()
            return
        }
        if player[.team] == Team.spectator.rawValue, player.flags.contains(.scoreboard) {
            try drawTournamentScoreboard()
            return
        }
        let separation: Float
        switch stereoView {
        case 0: separation = 0
        case 1: separation = -variable(.stereoSeparation).value / 2
        case Self.rightEye: separation = variable(.stereoSeparation).value / 2
        default: throw error("CG_DrawActive: Undefined stereoView")
        }
        clearTiles()
        let base = view.renderView.origin
        if separation != 0 {
            view.renderView.origin = ClientMath.multiplyAdd(base, -separation, view.renderView.axis.left)
        }
        services.renderScene(view.renderView)
        if separation != 0 { view.renderView.origin = base }
        try draw2D()
    }

    /// Draws the 2D screen: the intermission's scoreboard, or the status bar, crosshair, panels, votes,
    /// lagometer, corners, warmup, scoreboard and centre print (`CG_Draw2D`, `cg_draw.c`).
    ///
    /// - Throws: `EngineError` from the parts that register media or read commands.
    private mutating func draw2D() throws(EngineError) {
        if view.isLevelShot || variable(.draw2D).integer == 0 { return }
        guard let player = view.snapshot?.player else { return }
        if player.movementType == MovementType.intermission.rawValue {
            try drawIntermission()
            return
        }
        if player[.team] == Team.spectator.rawValue {
            drawSpectator()
            drawCrosshair()
            try drawCrosshairNames()
        } else {
            if !screen.isShowingScores, player[.health] > 0 {
                drawStatusBar()
                drawAmmunitionWarning()
                drawCrosshair()
                try drawCrosshairNames()
                try drawWeaponSelect()
                try drawHoldableItem()
                drawReward()
            }
            if level.gameType >= GameType.team.rawValue { drawTeamInfo() }
        }
        drawVote()
        drawTeamVote()
        try drawLagometer()
        drawUpperRight()
        drawLowerRight()
        try drawLowerLeft()
        if !drawFollow() { drawWarmup() }
        screen.isScoreboardShowing = try drawScoreboard()
        if !screen.isScoreboardShowing { drawCentreString() }
    }

    /// Draws the intermission: the centre print in single player, otherwise the scoreboard
    /// (`CG_DrawIntermission`, `cg_draw.c`).
    ///
    /// - Throws: `EngineError` when a deferred player can't be loaded.
    private mutating func drawIntermission() throws(EngineError) {
        if level.gameType == GameType.singlePlayer.rawValue {
            drawCentreString()
            return
        }
        screen.scoreFadeTime = view.time
        screen.isScoreboardShowing = try drawScoreboard()
    }
}
