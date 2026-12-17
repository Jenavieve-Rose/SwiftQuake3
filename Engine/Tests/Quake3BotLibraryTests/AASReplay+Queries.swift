// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Collision
import Quake3Foundation

extension AASReplay {
    /// Writes the area, presence, cluster and ground face of random points (`Points`).
    ///
    /// - Parameters:
    ///   - seed: The query's seed.
    ///   - count: The number of points.
    mutating func points(seed: Int, count: Int) {
        var draws = AASDraws(seed: Int32(truncatingIfNeeded: seed))
        for _ in 0..<count {
            let point = draws.point(in: world)
            let area = world.areaNumber(at: point, engine: engine)
            var row = [
                "point", point.spacedBits, String(area), String(world.presence(at: point, engine: engine).rawValue),
            ]
            if area != 0 {
                let face = world.groundFace(ofArea: area, under: point) ?? -1
                row += [String(world.cluster(ofArea: area, engine: engine)), String(face)]
            }
            write(row)
        }
    }

    /// Writes the traces of a player's box along random lines that start in an area (`Traces`).
    ///
    /// - Parameters:
    ///   - seed: The query's seed.
    ///   - count: The number of lines.
    ///   - presence: The way of being present, as a number.
    ///   - passEntity: The entity to ignore, below 0 for none.
    mutating func traces(seed: Int, count: Int, presence: Int, passEntity: Int) {
        var draws = AASDraws(seed: Int32(truncatingIfNeeded: seed))
        for _ in 0..<count {
            let start = draws.openPoint(in: world, engine: engine)
            let end = draws.end(near: start)
            let trace = world.traceClientBox(
                from: start, to: end, presence: AASPresence(rawValue: Int32(presence)),
                passEntity: Int32(passEntity), engine: engine)
            let face = world.endFace(of: trace) ?? -1
            write([
                "trace", trace.startsInSolid ? "1" : "0", [trace.fraction].spacedBits, trace.endPosition.spacedBits,
                String(trace.entity), String(trace.lastArea), String(trace.area), String(trace.plane), String(face),
            ])
        }
    }

    /// Writes the areas random lines pass through, with their entry points (`TraceAreas`).
    ///
    /// - Parameters:
    ///   - seed: The query's seed.
    ///   - count: The number of lines.
    ///   - maximum: The most areas for each line, at most 64.
    mutating func traceAreas(seed: Int, count: Int, maximum: Int) {
        var draws = AASDraws(seed: Int32(truncatingIfNeeded: seed))
        for _ in 0..<count {
            let start = draws.openPoint(in: world, engine: engine)
            let end = draws.end(near: start)
            let areas = world.traceAreas(from: start, to: end, maximum: min(maximum, 64), engine: engine)
            write(["areas", String(areas.count)] + areas.map { "\($0.area) \($0.point.spacedBits)" })
        }
    }

    /// Writes the areas random boxes touch (`Boxes`).
    ///
    /// - Parameters:
    ///   - seed: The query's seed.
    ///   - count: The number of boxes.
    mutating func boxes(seed: Int, count: Int) {
        var draws = AASDraws(seed: Int32(truncatingIfNeeded: seed))
        for _ in 0..<count {
            let center = draws.point(in: world)
            var mins = Vector3.zero
            var maxs = Vector3.zero
            for axis in 0..<3 {
                let half = draws.unit() * 256
                mins[axis] = center[axis] - half
                maxs[axis] = center[axis] + half
            }
            let areas = world.boxAreas(mins: mins, maxs: maxs, maximum: 128, engine: engine)
            write(["boxes", String(areas.count)] + areas.map(String.init))
        }
    }

    /// Writes the information of random area numbers, some out of range (`Information`).
    ///
    /// - Parameters:
    ///   - seed: The query's seed.
    ///   - count: The number of areas.
    mutating func information(seed: Int, count: Int) {
        var draws = AASDraws(seed: Int32(truncatingIfNeeded: seed))
        for _ in 0..<count {
            let area = Int32(draws.choice(world.file.areas.count + 4) - 2)
            let info = world.areaInfo(area, engine: engine)
            let presence = world.presence(ofArea: area, engine: engine)
            var row = ["info", String(area), info == nil ? "0" : String(AASAreaInfo.size), String(presence.rawValue)]
            if let info {
                row += [
                    String(info.cluster), String(info.contents.rawValue), String(info.flags.rawValue),
                    String(info.presence.rawValue), info.mins.spacedBits, info.maxs.spacedBits, info.center.spacedBits,
                ]
            }
            write(row)
        }
    }

    /// Writes whether points near random faces are inside them, and a player box's distances from their planes
    /// (`Faces`).
    ///
    /// - Parameters:
    ///   - seed: The query's seed.
    ///   - count: The number of faces.
    mutating func faces(seed: Int, count: Int) {
        let file = world.file
        guard file.faces.count >= 2 else { return }
        var draws = AASDraws(seed: Int32(truncatingIfNeeded: seed))
        for _ in 0..<count {
            let number = 1 + draws.choice(file.faces.count - 1)
            let face = file.faces[number]
            let edge = file.edges[Int(file.edgeIndex[Int(face.firstEdge)].magnitude)]
            var point = file.vertexes[Int(edge.start)]
            for axis in 0..<3 { point[axis] += draws.signed() * 32 }
            let epsilon: Float = [0, 0.01, 1][draws.choice(3)]
            let normal = file.planes[Int(face.plane)].normal
            let distances = [false, true].map { isBack in
                AASWorld.boxOriginDistanceFromPlane(
                    normal: normal, mins: Vector3(-15, -15, -24), maxs: Vector3(15, 15, 32), backSide: isBack)
            }
            let isInside = world.isPoint(point, insideFace: Int32(number), epsilon: epsilon)
            write(["face", String(number), point.spacedBits, isInside ? "1" : "0", distances.spacedBits])
        }
    }

    /// Updates random entities with made-up states, then writes every area's entities and the free links
    /// (`Entities`).
    ///
    /// - Parameters:
    ///   - seed: The query's seed.
    ///   - count: The number of updates.
    ///   - maximum: One more than the highest entity number to update.
    mutating func updateEntities(seed: Int, count: Int, maximum: Int) {
        var draws = AASDraws(seed: Int32(truncatingIfNeeded: seed))
        let inlineModels = engine.map?.modelCount ?? 0
        for _ in 0..<count {
            let entity = Int32(draws.choice(maximum))
            let kind = draws.choice(8)
            var state = BotEntityState()
            state.type = Int32(draws.choice(5))
            state.flags = Int32(draws.choice(4))
            state.origin = draws.point(in: world)
            state.oldOrigin = state.origin
            if kind >= 4 && kind < 6 && inlineModels > 1 {
                state.solid = BotEntityState.solidModel
                state.modelIndex = Int32(1 + draws.choice(inlineModels - 1))
            } else {
                state.solid = kind < 6 ? BotEntityState.solidBox : 0
                state.modelIndex = Int32(draws.choice(4))
            }
            if kind < 2 {
                state.mins = Vector3(-15, -15, -24)
                state.maxs = Vector3(15, 15, 32)
            } else {
                for axis in 0..<3 {
                    state.maxs[axis] = draws.unit() * 64
                    state.mins[axis] = -draws.unit() * 64
                }
            }
            if kind == 6 { state.angles.y = draws.signed() * 180 }
            let status = world.updateEntity(entity, state: kind == 7 ? nil : state, engine: engine)
            write(
                ["update", String(entity), String(status.rawValue)]
                    + world.linkedAreas(ofEntity: entity).map(String.init))
        }
        for area in 0..<Int32(world.file.areas.count) {
            let entities = world.linkedEntities(inArea: area)
            if !entities.isEmpty { write(["linked", String(area)] + entities.map(String.init)) }
        }
        write(["free", String(world.freeLinkCount)])
    }

    /// Writes an entity's stored information, the next valid entity, the nearest with its model, and the first mover
    /// with its model (`Entity`).
    ///
    /// - Parameter number: The entity's number.
    mutating func entity(_ number: Int32) {
        guard world.entities.indices.contains(Int(number)) else {
            write(["entity", String(number), "none"])
            return
        }
        let info = world.entities[Int(number)].info
        let vectors = [info.origin, info.angles, info.oldOrigin, info.lastVisibleOrigin, info.mins, info.maxs]
        write([
            "entity", info.isValid ? "1" : "0", String(info.type), String(info.flags), String(info.number),
            [info.lastUpdateTime, info.updateInterval].spacedBits, vectors.map(\.spacedBits).joined(separator: " "),
            [info.groundEntity, info.solid, info.modelIndex, info.modelIndex2].map(String.init).joined(separator: " "),
        ])
        write([
            "next", String(world.nextEntity(after: number)), "nearest",
            String(world.nearestEntity(to: info.origin, model: info.modelIndex)),
        ])
        let mover = world.originOfMover(withModel: info.modelIndex)
        write(["mover", mover == nil ? "0" : "1"] + (mover.map { [$0.spacedBits] } ?? []))
    }

    /// Writes every map entity's keys read as text, a vector, a float and an integer, then two numbers out of range
    /// (`Epairs`).
    mutating func entityPairs() {
        let entities = world.bspEntities
        var number = entities.next(after: 0)
        var last: Int32 = 0
        while number != 0 {
            last = number
            let classname = entities.value(forKey: "classname", in: number, capacity: 128, engine: engine)
            let origin = entities.vector(forKey: "origin", in: number, engine: engine)
            let angle = entities.float(forKey: "angle", in: number, engine: engine)
            let flags = entities.integer(forKey: "spawnflags", in: number, engine: engine)
            let model = entities.value(forKey: "model", in: number, capacity: 4, engine: engine)
            let found = { (value: Any?) in value == nil ? "0" : "1" }
            write([
                "epairs", String(number), found(classname), classname ?? "",
                found(origin) + " " + (origin ?? .zero).spacedBits, found(angle) + " " + [angle ?? 0].spacedBits,
                found(flags) + " " + String(flags ?? 0), found(model) + " " + (model ?? ""),
            ])
            number = entities.next(after: number)
        }
        for outside in [0, last + 1] {
            let found = entities.value(forKey: "classname", in: outside, capacity: 128, engine: engine)
            write(["range", String(outside), found == nil ? "0" : "1"])
        }
    }
}
