// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws the upper-right column, top down: the team overlay, the snapshot counters, the frame rate,
    /// the level timer and the last attacker (`CG_DrawUpperRight`, `cg_draw.c`).
    mutating func drawUpperRight() {
        var y: Float = 0
        if level.gameType >= GameType.team.rawValue, variable(.drawTeamOverlay).integer == 1 {
            y = drawTeamOverlay(y: y, isRight: true, isUpper: true)
        }
        if variable(.drawSnapshot).integer != 0 { y = drawSnapshotCounters(y: y) }
        if variable(.drawFramesPerSecond).integer != 0 { y = drawFramesPerSecond(y: y) }
        if variable(.drawTimer).integer != 0 { y = drawTimer(y: y) }
        if variable(.drawAttacker).integer != 0 { _ = drawAttacker(y: y) }
    }

    /// Draws the head and name of whoever last hurt the player, for ten seconds
    /// (`CG_DrawAttacker`, `cg_draw.c`).
    ///
    /// - Parameter y: The top of the free space in the layout.
    /// - Returns: The top of the space left below.
    private mutating func drawAttacker(y: Float) -> Float {
        let predicted = view.predictedPlayerState
        if predicted[.health] <= 0 || screen.attackerTime == 0 { return y }
        let client = predicted[.attacker]
        if client < 0 || client >= Int32(Self.clientCount) || client == view.snapshot?.player.clientNumber {
            return y
        }
        if view.time - screen.attackerTime > Self.attackerHeadTime {
            screen.attackerTime = 0
            return y
        }
        let size = Float(Self.iconSize) * Float(1.25)
        drawHead(x: 640 - size, y: y, width: size, height: size, client: client, angles: Vector3(0, 180, 0))
        let information = configurationString(GameConfigurationStrings.players + Int(client))
        let name = Self.value(of: "n", in: information)
        let below = y + size
        drawBigString(
            x: 640 - Self.drawnLength(name) * Self.bigCharacterSize, y: Int32(truncating: below), text: name,
            alpha: 0.5)
        return below + Float(Self.bigCharacterSize) + 2
    }

    /// Draws the latest snapshot's time and number and the last server command's
    /// (`CG_DrawSnapshot`, `cg_draw.c`).
    ///
    /// - Parameter y: The top of the free space in the layout.
    /// - Returns: The top of the space left below.
    private func drawSnapshotCounters(y: Float) -> Float {
        let text = QVMFormat.format(
            "time:%i snap:%i cmd:%i",
            arguments: [
                .integer(view.snapshot?.serverTime ?? 0), .integer(view.latestSnapshotNumber),
                .integer(level.serverCommandSequence),
            ])
        let width = Self.drawnLength(text) * Self.bigCharacterSize
        drawBigString(x: 635 - width, y: Int32(truncating: y + 2), text: text, alpha: 1)
        return y + Float(Self.bigCharacterSize) + 4
    }

    /// Draws the frame rate averaged over the last four frames, from the engine's clock
    /// (`CG_DrawFPS`, `cg_draw.c`).
    ///
    /// - Parameter y: The top of the free space in the layout.
    /// - Returns: The top of the space left below.
    private mutating func drawFramesPerSecond(y: Float) -> Float {
        let clock = services.milliseconds()
        let frames = Int32(ClientGameMeters.frameRateFrames)
        screen.meters.frameTimes[Int(screen.meters.frameTimeIndex % frames)] = clock - screen.meters.previousFrameClock
        screen.meters.previousFrameClock = clock
        screen.meters.frameTimeIndex += 1
        if screen.meters.frameTimeIndex > frames {
            let total = max(screen.meters.frameTimes.reduce(0, &+), 1)
            let text = QVMFormat.format("%ifps", arguments: [.integer(1000 * frames / total)])
            let width = Self.drawnLength(text) * Self.bigCharacterSize
            drawBigString(x: 635 - width, y: Int32(truncating: y + 2), text: text, alpha: 1)
        }
        return y + Float(Self.bigCharacterSize) + 4
    }

    /// Draws the time since the level started as minutes and seconds (`CG_DrawTimer`, `cg_draw.c`).
    ///
    /// - Parameter y: The top of the free space in the layout.
    /// - Returns: The top of the space left below.
    private func drawTimer(y: Float) -> Float {
        var seconds = (view.time - level.levelStartTime) / 1000
        let minutes = seconds / 60
        seconds -= minutes * 60
        let tens = seconds / 10
        seconds -= tens * 10
        let text = QVMFormat.format("%i:%i%i", arguments: [.integer(minutes), .integer(tens), .integer(seconds)])
        let width = Self.drawnLength(text) * Self.bigCharacterSize
        drawBigString(x: 635 - width, y: Int32(truncating: y + 2), text: text, alpha: 1)
        return y + Float(Self.bigCharacterSize) + 4
    }

    /// Draws the player's teammates with their location, health, armour, weapon and powerups
    /// (`CG_DrawTeamOverlay`, `cg_draw.c`).
    ///
    /// - Parameters:
    ///   - y: The edge of the free space in the layout: its top when `isUpper`, otherwise its bottom.
    ///   - isRight: A Boolean value that indicates whether the overlay sits against the right edge.
    ///   - isUpper: A Boolean value that indicates whether the overlay grows down from `y` rather than up.
    /// - Returns: The edge of the space left, truncated to a whole unit as id's integer return does.
    mutating func drawTeamOverlay(y: Float, isRight: Bool, isUpper: Bool) -> Float {
        if variable(.drawTeamOverlay).integer == 0 { return y }
        guard let team = view.snapshot?.player[.team], team == Team.red.rawValue || team == Team.blue.rawValue
        else { return y }
        let count = Int(min(screen.sortedTeamPlayerCount, 8))
        let members = screen.sortedTeamPlayers.prefix(count).map { level.clients[Int($0) & (Self.clientCount - 1)] }
            .filter { $0.isValid && $0.team == team }
        if members.isEmpty { return y }
        let nameWidth = min(members.map { Self.drawnLength($0.name) }.max() ?? 0, Self.overlayNameWidth)
        var locationWidth: Int32 = 0
        for index in 1..<Self.locationCount {
            let text = configurationString(GameConfigurationStrings.locations + index)
            if !text.isEmpty { locationWidth = max(locationWidth, Self.drawnLength(text)) }
        }
        locationWidth = min(locationWidth, Self.overlayLocationWidth)
        let tiny = Self.tinyCharacterSize
        let width = (nameWidth + locationWidth + 4 + 7) * tiny
        let x: Int32 = isRight ? 640 - width : 0
        let height = Int32(members.count) * tiny
        var y = y
        let result: Float
        if isUpper {
            result = Float(Int32(truncating: y + Float(height)))
        } else {
            y -= Float(height)
            result = Float(Int32(truncating: y))
        }
        services.setColour(team == Team.red.rawValue ? [1, 0, 0, 0.33] : [0, 0, 1, 0.33])
        drawPicture(
            x: Float(x), y: y, width: Float(width), height: Float(height), shader: level.media.shaders.teamStatusBar)
        services.setColour(nil)
        for member in members {
            drawTeamOverlayLine(
                member, x: x, y: y, widths: (nameWidth, locationWidth, width), isRight: isRight)
            y += Float(tiny)
        }
        return result
    }

    /// Draws one teammate's line of the team overlay (the loop body of `CG_DrawTeamOverlay`).
    ///
    /// - Parameters:
    ///   - member: The teammate.
    ///   - x: The overlay's left in the layout.
    ///   - y: The line's top in the layout.
    ///   - widths: The name and location columns' widths in characters, and the overlay's width in the layout.
    ///   - isRight: A Boolean value that indicates whether the overlay sits against the right edge.
    private func drawTeamOverlayLine(
        _ member: ClientInformation, x: Int32, y: Float, widths: (name: Int32, location: Int32, total: Int32),
        isRight: Bool
    ) {
        let tiny = Self.tinyCharacterSize
        let top = Int32(truncating: y)
        let white: SIMD4<Float> = [1, 1, 1, 1]
        drawString(
            x: x + tiny, y: top, text: member.name, colour: white, isColourForced: false, hasShadow: false,
            characterWidth: tiny, characterHeight: tiny, maximumCount: Self.overlayNameWidth)
        if widths.location != 0 {
            var location = configurationString(GameConfigurationStrings.locations + Int(member.location))
            if location.isEmpty { location = "unknown" }
            drawString(
                x: x + tiny * 2 + tiny * widths.name, y: top, text: location, colour: white, isColourForced: false,
                hasShadow: false, characterWidth: tiny, characterHeight: tiny, maximumCount: Self.overlayLocationWidth)
        }
        let status = QVMFormat.format("%3i %3i", arguments: [.integer(member.health), .integer(member.armour)])
        var left = x + tiny * 3 + tiny * widths.name + tiny * widths.location
        drawString(
            x: left, y: top, text: status, colour: Self.healthColour(health: member.health, armour: member.armour),
            isColourForced: false, hasShadow: false, characterWidth: tiny, characterHeight: tiny, maximumCount: 0)
        left += tiny * 3
        let weapon = Int(member.currentWeapon)
        let icon = weapons.indices.contains(weapon) ? weapons[weapon].weaponIcon : 0
        drawPicture(
            x: Float(left), y: y, width: Float(tiny), height: Float(tiny),
            shader: icon != 0 ? icon : level.media.shaders.deferShader)
        left = isRight ? x : x + widths.total - tiny
        for powerup in 0...Int32(Powerup.allCases.count) where member.powerups & (1 << powerup) != 0 {
            guard let item = Self.powerupItem(powerup), let name = GameItem.all[item].icon else { continue }
            drawPicture(
                x: Float(left), y: y, width: Float(tiny), height: Float(tiny),
                shader: services.registerShader(name, hasMipmaps: true))
            left += isRight ? -tiny : tiny
        }
    }

    /// How long the last attacker's head shows, in milliseconds (`ATTACKER_HEAD_TIME`).
    static let attackerHeadTime: Int32 = 10_000

    /// The size of the team overlay's characters in the layout (`TINYCHAR_WIDTH`, `TINYCHAR_HEIGHT`).
    static let tinyCharacterSize: Int32 = 8

    /// The most characters of a name the team overlay shows (`TEAM_OVERLAY_MAXNAME_WIDTH`).
    static let overlayNameWidth: Int32 = 12

    /// The most characters of a location the team overlay shows (`TEAM_OVERLAY_MAXLOCATION_WIDTH`).
    static let overlayLocationWidth: Int32 = 16

    /// The number of location names a map may have (`MAX_LOCATIONS`).
    static let locationCount = 64
}
