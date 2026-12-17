// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3BotLibrary
import Quake3Foundation
import Quake3TestSupport

extension GoalReplay {
    /// Runs a step that reaches the item configuration, the level items or the goal choices.
    ///
    /// - Parameter step: The step.
    /// - Returns: `true` if the verb belongs to the items; otherwise, `false`.
    mutating func runItemStep(_ step: ReferenceTrace.Step) -> Bool {
        switch step.verb {
        case "iteminfo": writeItemInformation()
        case "levelitems":
            writeLevelItems()
            writePlaces()
        case "goalentities":
            draws = AASDraws(seed: IntelligenceReplay.integer(step.field(1)))
            updateItemEntities(first: IntelligenceReplay.integer(step.field(0)))
        case "goalchoose":
            draws = AASDraws(seed: IntelligenceReplay.integer(step.field(1)))
            chooseGoals(
                IntelligenceReplay.integer(step.field(0)), count: Int(IntelligenceReplay.integer(step.field(2))))
        case "goalavoid":
            let handle = IntelligenceReplay.integer(step.field(0))
            let number = IntelligenceReplay.integer(step.field(1))
            library.setAvoidGoalTime(
                handle, number: number, time: IntelligenceReplay.float(step.field(2)), world: engine)
            write("avoidtime", [library.avoidGoalTime(handle, number: number, world: engine)].spacedBits)
        default: return false
        }
        return true
    }

    /// The level items with a goal area, in list order: where starts and goals are drawn from (`Starts`).
    var starts: [LevelItem] { library.goals.levelItems.filter { $0.goalArea != 0 } }

    /// Writes every item of the item configuration, or `none` without one.
    private mutating func writeItemInformation() {
        guard let items = library.goals.items?.items else { return write("iteminfo", "none") }
        for item in items {
            write(
                "iteminfo", String(item.number), item.className, item.name, item.model, String(item.modelIndex),
                String(item.type), String(item.index), [item.respawnTime].spacedBits, item.mins.spacedBits,
                item.maxs.spacedBits)
        }
    }

    /// Writes every level item in list order: its numbers, flags, weight, origins, entity and time-out.
    mutating func writeLevelItems() {
        for item in library.goals.levelItems {
            write(
                "levelitem", String(item.number), String(item.itemInfo), String(item.flags.rawValue),
                [item.weight].spacedBits, item.origin.spacedBits, String(item.goalArea), item.goalOrigin.spacedBits,
                String(item.entity), [item.timeout].spacedBits)
        }
    }

    /// Writes the map locations, then each camp spot's goal and the zero that ends them (`BotGetNextCampSpotGoal`).
    private mutating func writePlaces() {
        for location in library.goals.locations {
            write("maplocation", location.name, location.origin.spacedBits, String(location.area))
        }
        var number: Int32 = 0
        repeat {
            var goal = BotGoal()
            number = library.nextCampSpotGoal(after: number, into: &goal)
            write("campspot", result: number, goal: goal)
        } while number != 0
    }

    /// Gives the library an item entity for each level item that isn't a roam goal, and one copying a drawn one,
    /// twice each so that each stands still; then matches them to the level items and writes the items.
    ///
    /// - Parameter first: The first entity's number.
    private mutating func updateItemEntities(first: Int32) {
        let items = library.goals.levelItems.filter { !$0.flags.contains(.roam) }
        let information = library.goals.items?.items ?? []
        let copied = items.isEmpty ? 0 : draws.choice(items.count)
        for _ in 0..<2 where !items.isEmpty {
            for index in 0...items.count {
                let item = items[index < items.count ? index : copied]
                let info = information[Int(item.itemInfo)]
                var state = BotEntityState()
                state.type = 2
                state.solid = 2
                state.modelIndex = info.modelIndex
                state.origin = item.origin
                state.oldOrigin = item.origin
                state.mins = info.mins
                state.maxs = info.maxs
                _ = library.updateEntity(first + Int32(index), state: state, world: engine)
            }
        }
        library.updateEntityItems(world: engine)
        writeLevelItems()
    }

    /// Writes every level item's avoid time for a goal state, in list order, in one row.
    ///
    /// - Parameter handle: The goal state.
    private mutating func writeAvoidTimes(_ handle: Int32) {
        let times = library.goals.levelItems.map { library.avoidGoalTime(handle, number: $0.number, world: engine) }
        write(["avoid"] + times.map { [$0].spacedBits })
    }

    /// Chooses a long-term goal, then a nearby one, for drawn inventories and starts, writing each goal, whether
    /// the start touches it, and the avoid times after (`ChooseGoals`).
    ///
    /// - Parameters:
    ///   - handle: The goal state.
    ///   - count: How many draws.
    private mutating func chooseGoals(_ handle: Int32, count: Int) {
        let maximumTimes: [Float] = [50, 100, 200, 400]
        let starts = starts
        for _ in 0..<(starts.isEmpty ? 0 : count) {
            let inventory = drawInventory()
            let origin = starts[draws.choice(starts.count)].goalOrigin
            library.emptyGoalStack(handle, world: engine)
            if draws.choice(4) == 0 { library.resetAvoidGoals(handle, world: engine) }
            let chosen = library.chooseLongTermGoal(
                handle, origin: origin, inventory: inventory, travelFlags: .default, world: engine)
            let longTerm = library.topGoal(handle, world: engine) ?? BotGoal()
            write("ltg", result: chosen ? 1 : 0, goal: longTerm)
            let nearby = library.chooseNearbyGoal(
                handle, origin: origin, inventory: inventory, travelFlags: .default,
                longTermGoal: chosen ? longTerm : nil, maximumTime: maximumTimes[draws.choice(4)], world: engine)
            let goal = library.topGoal(handle, world: engine) ?? BotGoal()
            write("nbg", result: nearby ? 1 : 0, goal: goal)
            write(
                "touching", library.isTouchingGoal(origin, longTerm, world: engine) ? "1" : "0",
                library.isTouchingGoal(origin, goal, world: engine) ? "1" : "0")
            writeAvoidTimes(handle)
        }
    }
}
