// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_routealt.c (`AAS_AlternativeRouteGoals`, `AAS_AltRoutingFloodCluster_r`,
// `AAS_InitAlternativeRouting`, `AAS_ShutdownAlternativeRouting`)

public import Quake3Foundation

extension AASWorld {
    /// Returns goals through which a bot can take another way to a goal than the shortest
    /// (`AAS_AlternativeRouteGoals`).
    ///
    /// Mid-range areas are the areas of the kinds asked for, with reachabilities, reachable from the start in at most
    /// 1.1 times the shortest route's time and reaching the goal in at most 0.8 times it, compared in single precision
    /// as id's code did. They are grouped by touching faces; each group gives one goal, its area nearest the group's
    /// centre, in the order of each group's lowest area.
    ///
    /// ```swift
    /// let goals = world.alternativeRouteGoals(from: start, area: startArea, toArea: goalArea, flags: .default,
    ///     maximum: 8, kinds: [.clusterPortals], engine: engine)
    /// ```
    ///
    /// - Parameters:
    ///   - start: Where the bot is.
    ///   - area: The bot's area.
    ///   - goal: The goal's area.
    ///   - flags: The travel flags the routes may use.
    ///   - maximum: The most goals wanted.
    ///   - kinds: Which areas may be goals.
    ///   - engine: Where areas out of range are printed.
    /// - Returns: The goals; none when either area is 0.
    public mutating func alternativeRouteGoals(
        from start: Vector3, area: Int32, toArea goal: Int32, flags: AASRouteFlags, maximum: Int,
        kinds: AASAlternativeRouteKinds, engine: some BotLibraryImport
    ) -> [AASAlternativeRouteGoal] {
        guard area != 0, goal != 0 else { return [] }
        let shortest = travelTime(fromArea: area, origin: start, toArea: goal, flags: flags, engine: engine)
        routing.midRangeAreas = Array(repeating: AASMidRangeArea(), count: file.areas.count)
        for candidate in file.areas.indices.dropFirst() {
            let contents = file.areaSettings[candidate].contents
            if !kinds.contains(.all), !(kinds.contains(.clusterPortals) && contents.contains(.clusterPortal)),
                !(kinds.contains(.viewPortals) && contents.contains(.viewPortal))
            {
                continue
            }
            if file.areaSettings[candidate].reachableAreaCount == 0 { continue }
            let toCandidate = travelTime(
                fromArea: area, origin: start, toArea: Int32(candidate), flags: flags, engine: engine)
            if toCandidate == 0 || Float(toCandidate) > Float(1.1) * Float(shortest) { continue }
            let toGoal = travelTime(fromArea: Int32(candidate), origin: nil, toArea: goal, flags: flags, engine: engine)
            if toGoal == 0 || Float(toGoal) > Float(0.8) * Float(shortest) { continue }
            routing.midRangeAreas[candidate] = AASMidRangeArea(
                isValid: true, startTime: UInt16(truncatingIfNeeded: toCandidate),
                goalTime: UInt16(truncatingIfNeeded: toGoal))
        }
        var goals: [AASAlternativeRouteGoal] = []
        for candidate in file.areas.indices.dropFirst() where routing.midRangeAreas[candidate].isValid {
            let group = floodMidRangeGroup(from: Int32(candidate))
            let best = Int(nearestToCentre(of: group))
            let times = routing.midRangeAreas[best]
            goals.append(
                AASAlternativeRouteGoal(
                    origin: file.areas[best].center, area: Int32(best), startTravelTime: times.startTime,
                    goalTravelTime: times.goalTime,
                    extraTravelTime: UInt16(
                        truncatingIfNeeded: Int32(times.startTime) + Int32(times.goalTime) - shortest)))
            if goals.count >= maximum { break }
        }
        return goals
    }

    /// Takes the group of mid-range areas joined by faces to an area out of the candidates, in the order id's
    /// recursion found them (`AAS_AltRoutingFloodCluster_r`).
    ///
    /// The recursion is a stack of areas with the next face of each to look through, so a large group can't
    /// overflow the thread's stack.
    ///
    /// - Parameter first: An area of the group, still a candidate.
    /// - Returns: The group's areas, `first` first.
    private mutating func floodMidRangeGroup(from first: Int32) -> [Int32] {
        var group = [first]
        routing.midRangeAreas[Int(first)].isValid = false
        var stack: [(area: Int32, face: Int32)] = [(first, 0)]
        while let top = stack.last {
            let area = file.areas[Int(top.area)]
            guard top.face < area.faceCount else {
                stack.removeLast()
                continue
            }
            stack[stack.count - 1].face += 1
            let face = file.faces[Int(abs(file.faceIndex[Int(area.firstFace + top.face)]))]
            let other = face.frontArea == top.area ? face.backArea : face.frontArea
            guard other != 0, routing.midRangeAreas[Int(other)].isValid else { continue }
            group.append(other)
            routing.midRangeAreas[Int(other)].isValid = false
            stack.append((other, 0))
        }
        return group
    }

    /// Returns the area of a group whose centre is nearest the mean of their centres.
    ///
    /// The mean is the sum in single precision scaled by `1.0 / count` in double, as id's `VectorScale` did; the
    /// first of equally near areas wins.
    ///
    /// - Parameter group: The areas, at least one.
    /// - Returns: The nearest area.
    private func nearestToCentre(of group: [Int32]) -> Int32 {
        var sum = Vector3.zero
        for area in group { sum += file.areas[Int(area)].center }
        let scale = 1.0 / Double(group.count)
        let mean = Vector3(Float(Double(sum.x) * scale), Float(Double(sum.y) * scale), Float(Double(sum.z) * scale))
        var bestDistance: Float = 999_999
        var best: Int32 = 0
        for area in group {
            let distance = (mean - file.areas[Int(area)].center).length
            if distance < bestDistance {
                bestDistance = distance
                best = area
            }
        }
        return best
    }
}
