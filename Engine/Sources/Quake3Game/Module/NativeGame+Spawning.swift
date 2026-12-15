// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// The names of the game types as a map's `gametype` key lists them (`gametypeNames`, `g_spawn.c`).
    static let gameTypeNames = [
        "ffa", "tournament", "single", "team", "ctf", "oneflag", "obelisk", "harvester", "teamtournament",
    ]

    /// Spawns every entity of the map's text, the world first (`G_SpawnEntitiesFromString`, `g_spawn.c`).
    ///
    /// - Throws: `EngineError.drop` when the text is malformed, has no entities, or a spawn fails.
    mutating func spawnEntitiesFromText() throws(EngineError) {
        level.isSpawning = true
        level.spawnVariables = []
        guard try parseSpawnVariables() else { throw .drop("SpawnEntities: no entities") }
        try spawnWorld()
        while try parseSpawnVariables() {
            try spawnFromVariables()
        }
        level.isSpawning = false
    }

    /// Spawns an entity from the level's spawn variables, unless the game type leaves it out
    /// (`G_SpawnGEntityFromSpawnVars`, `g_spawn.c`).
    ///
    /// - Throws: `EngineError` when there is no free entity or its spawn function fails.
    private mutating func spawnFromVariables() throws(EngineError) {
        let number = try spawn()
        for variable in level.spawnVariables {
            try parseField(variable.key, variable.value, of: number)
        }
        let gameType = variable(.gameType).integer
        let exclusions = [
            gameType == GameType.singlePlayer.rawValue ? "notsingle" : nil,
            gameType >= GameType.team.rawValue ? "notteam" : "notfree", "notq3a",
        ]
        for case let key? in exclusions where spawnInteger(key, default: "0") != 0 {
            try freeEntity(number)
            return
        }
        if let value = spawnString("gametype", default: nil).value, GameType.allCases.indices ~= Int(gameType),
            !value.gameBytes.contains(subsequence: Self.gameTypeNames[Int(gameType)].gameBytes)
        {
            try freeEntity(number)
            return
        }
        entities[number].state.position.base = entities[number].state.origin
        entities[number].shared.origin = entities[number].state.origin
        if try !callSpawn(number) { try freeEntity(number) }
    }

    /// Sets an entity's field from a key and value of the map (`G_ParseField`, `g_spawn.c`).
    ///
    /// Keys are compared ignoring case; a key the table doesn't know, or `light`, is ignored.
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - value: The value.
    ///   - number: The entity's number.
    /// - Throws: `EngineError.drop` when the module's pool is full.
    private mutating func parseField(_ key: String, _ value: String, of number: Int) throws(EngineError) {
        func vector() -> Vector3 {
            let parts = QVMLibrary.floats(from: value, count: 3)
            return Vector3(parts[0], parts[1], parts[2])
        }
        switch key.lowercasedASCII {
        case "classname": entities[number].classname = try newString(value)
        case "origin": entities[number].state.origin = vector()
        case "model": entities[number].model = try newString(value)
        case "model2": entities[number].model2 = try newString(value)
        case "spawnflags": entities[number].spawnFlags = QVMLibrary.integer(from: value)
        case "speed": entities[number].speed = QVMLibrary.float(from: value)
        case "target": entities[number].target = try newString(value)
        case "targetname": entities[number].targetName = try newString(value)
        case "message": entities[number].message = try newString(value)
        case "team": entities[number].team = try newString(value)
        case "wait": entities[number].wait = QVMLibrary.float(from: value)
        case "random": entities[number].random = QVMLibrary.float(from: value)
        case "count": entities[number].count = QVMLibrary.integer(from: value)
        case "health": entities[number].health = QVMLibrary.integer(from: value)
        case "dmg": entities[number].damage = QVMLibrary.integer(from: value)
        case "angles": entities[number].state.angles = vector()
        case "angle": entities[number].state.angles = Vector3(0, QVMLibrary.float(from: value), 0)
        case "targetshadername": entities[number].targetShaderName = try newString(value)
        case "targetshadernewname": entities[number].targetShaderNewName = try newString(value)
        default: break
        }
    }

    /// Runs the spawn function of an entity's class, or spawns the item it names (`G_CallSpawn`, `g_spawn.c`).
    ///
    /// - Parameter number: The entity's number.
    /// - Returns: `true` if the class has a spawn function; otherwise, `false`, after printing so.
    /// - Throws: `EngineError` when the spawn function fails.
    private mutating func callSpawn(_ number: Int) throws(EngineError) -> Bool {
        guard let classname = entities[number].classname else {
            print("G_CallSpawn: NULL classname\n")
            return false
        }
        if let index = GameItem.all.indices.dropFirst().first(where: { GameItem.all[$0].className == classname }) {
            try spawnItem(number, item: index)
            return true
        }
        guard let function = SpawnFunction(rawValue: classname) else {
            print("%s doesn't have a spawn function\n", .string(classname))
            return false
        }
        try run(function, on: number)
        return true
    }

    /// Runs a spawn function.
    ///
    /// - Parameters:
    ///   - function: The function.
    ///   - number: The entity's number.
    /// - Throws: `EngineError` when the function fails.
    private mutating func run(_ function: SpawnFunction, on number: Int) throws(EngineError) {
        switch function {
        case .infoNull, .funcGroup, .light: try freeEntity(number)
        case .infoNotNull, .infoCamp, .targetPosition: setOrigin(of: number, to: entities[number].state.origin)
        case .itemBotRoam, .infoPlayerIntermission, .miscTeleporterDestination: break
        case .miscModel: try freeEntity(number)
        case .funcDoor: try spawnDoor(number)
        case .funcPlat: try spawnPlatform(number)
        case .funcButton: try spawnButton(number)
        case .funcTrain: try spawnTrain(number)
        case .funcStatic: try spawnStatic(number)
        case .funcRotating: try spawnRotating(number)
        case .funcBobbing: try spawnBobbing(number)
        case .funcPendulum: try spawnPendulum(number)
        case .pathCorner:
            if entities[number].targetName == nil {
                print("path_corner with no targetname at %s\n", .string(vectorText(entities[number].state.origin)))
                try freeEntity(number)
            }
        case .miscPortalSurface: try spawnPortalSurface(number)
        case .miscPortalCamera: try spawnPortalCamera(number)
        case .shooterRocket: try spawnShooter(number, weapon: .rocketLauncher)
        case .shooterGrenade: try spawnShooter(number, weapon: .grenadeLauncher)
        case .shooterPlasma: try spawnShooter(number, weapon: .plasmaGun)
        case .infoPlayerDeathmatch: spawnDeathmatchPoint(number)
        case .infoPlayerStart:
            entities[number].classname = Self.spawnPointClass
            spawnDeathmatchPoint(number)
        case .teamRedPlayer, .teamBluePlayer, .teamRedSpawn, .teamBlueSpawn: break
        default: try runTriggerOrTarget(function, on: number)
        }
    }

    /// Runs a spawn function of a trigger, a timer or a target: the half of ``run(_:on:)`` for the entities that
    /// make things happen.
    ///
    /// - Parameters:
    ///   - function: The function; any other does nothing.
    ///   - number: The entity's number.
    /// - Throws: `EngineError` when the function fails.
    private mutating func runTriggerOrTarget(_ function: SpawnFunction, on number: Int) throws(EngineError) {
        switch function {
        case .triggerMultiple: try spawnMultipleTrigger(number)
        case .triggerAlways: spawnAlwaysTrigger(number)
        case .triggerPush: try spawnPushTrigger(number)
        case .targetPush: try spawnTargetPush(number)
        case .triggerTeleport: try spawnTeleportTrigger(number)
        case .triggerHurt: try spawnHurtTrigger(number)
        case .funcTimer: spawnTimer(number)
        case .targetGive: entities[number].use = .give
        case .targetRemovePowerups: entities[number].use = .removePowerups
        case .targetDelay: spawnTargetDelay(number)
        case .targetScore:
            if entities[number].count == 0 { entities[number].count = 1 }
            entities[number].use = .score
        case .targetPrint: entities[number].use = .print
        case .targetSpeaker: try spawnSpeaker(number)
        case .targetLaser: spawnLaser(number)
        case .targetTeleporter:
            if entities[number].targetName == nil {
                print(
                    "untargeted %s at %s\n", .string(entities[number].classname ?? ""),
                    .string(vectorText(entities[number].state.origin)))
            }
            entities[number].use = .teleporter
        case .targetRelay: entities[number].use = .relay
        case .targetKill: entities[number].use = .kill
        case .targetLocation:
            entities[number].think = .linkLocations
            entities[number].nextThink = level.time &+ 200
            setOrigin(of: number, to: entities[number].state.origin)
        default: break
        }
    }

    /// Sets up the level from the map's first entity (`SP_worldspawn`, `g_spawn.c`).
    ///
    /// - Throws: `EngineError.drop` when the first entity isn't the world, and `EngineError` when an engine call
    ///   fails.
    private mutating func spawnWorld() throws(EngineError) {
        guard spawnString("classname", default: "").value?.matchesIgnoringCase("worldspawn") == true else {
            throw .drop("SP_worldspawn: The first entity isn't 'worldspawn'")
        }
        let strings = GameConfigurationStrings.self
        try services.setConfigurationString(strings.gameVersionText, at: strings.gameVersion, in: &self)
        try services.setConfigurationString(
            QVMFormat.format("%i", .integer(level.startTime)), at: strings.levelStartTime, in: &self)
        try services.setConfigurationString(spawnText("music", default: ""), at: strings.music, in: &self)
        try services.setConfigurationString(spawnText("message", default: ""), at: strings.message, in: &self)
        try services.setConfigurationString(variable(.messageOfTheDay).text, at: strings.messageOfTheDay, in: &self)
        try services.setVariable("g_gravity", to: spawnText("gravity", default: "800"))
        try services.setVariable("g_enableDust", to: spawnText("enableDust", default: "0"))
        try services.setVariable("g_enableBreath", to: spawnText("enableBreath", default: "0"))
        entities[Self.worldEntity].state.number = Int32(Self.worldEntity)
        entities[Self.worldEntity].classname = "worldspawn"
        try services.setConfigurationString("", at: strings.warmUp, in: &self)
        if variable(.restarted).integer != 0 {
            try services.setVariable("g_restarted", to: "0")
            level.warmUpTime = 0
        } else if variable(.doWarmUp).integer != 0 {
            level.warmUpTime = -1
            try services.setConfigurationString(
                QVMFormat.format("%i", .integer(level.warmUpTime)), at: strings.warmUp, in: &self)
            try logPrint("Warmup:\n")
        }
    }

    /// Returns the value of a key of the entity being spawned, which has a default.
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - defaultValue: The value when the entity has no such key.
    /// - Returns: The value.
    private func spawnText(_ key: String, default defaultValue: String) -> String {
        spawnString(key, default: defaultValue).value ?? defaultValue
    }
}
