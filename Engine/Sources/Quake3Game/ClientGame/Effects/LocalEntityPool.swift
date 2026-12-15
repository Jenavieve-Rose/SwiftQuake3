// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

/// The 512 local entities of `cgame` and their order (`cg_localEntities`, `cg_localents.c`).
///
/// id keeps the entities in a fixed array, linked into an active list (newest first) and a free list. The pool
/// keeps the same array and links as slot numbers, because the order decides the order of render calls, and
/// because a full pool hands out the oldest entity's slot, even while it is being drawn.
///
/// ```swift
/// var pool = LocalEntityPool()
/// let index = pool.allocate()
/// pool[index].endTime = 1000
/// ```
struct LocalEntityPool: Sendable {
    /// The number of local entities (`MAX_LOCAL_ENTITIES`).
    static let capacity = 512

    /// The slot that stands for the active list's head and tail (`cg_activeLocalEntities`).
    static let sentinel = capacity

    /// The entities, by slot.
    private var entities = [LocalEntity](repeating: LocalEntity(), count: capacity)

    /// Each slot's newer neighbour in the active list, or its successor in the free list; the sentinel's is the
    /// newest entity.
    private var next = [Int?](repeating: nil, count: capacity + 1)

    /// Each slot's older neighbour in the active list, or `nil` for a free slot; the sentinel's is the oldest.
    private var previous = [Int?](repeating: nil, count: capacity + 1)

    /// The first free slot, or `nil` when all are active.
    private var firstFree: Int?

    /// Creates a pool with every slot free (`CG_InitLocalEntities`).
    init() {
        next[Self.sentinel] = Self.sentinel
        previous[Self.sentinel] = Self.sentinel
        firstFree = 0
        for index in 0..<(Self.capacity - 1) { next[index] = index + 1 }
    }

    /// Accesses the entity in a slot.
    ///
    /// - Parameter index: The slot, from 0 to 511.
    subscript(index: Int) -> LocalEntity {
        get { entities[index] }
        set { entities[index] = newValue }
    }

    /// The slot of the oldest active entity, or ``sentinel`` when none is active.
    var oldest: Int { previous[Self.sentinel] ?? Self.sentinel }

    /// Returns the slot of the entity after `index` going from oldest to newest, or ``sentinel`` at the end.
    ///
    /// - Parameter index: An active slot.
    /// - Returns: The next newer slot.
    func newer(than index: Int) -> Int { previous[index] ?? Self.sentinel }

    /// Frees an active entity's slot (`CG_FreeLocalEntity`).
    ///
    /// - Parameter index: The slot.
    /// - Returns: `false` if the slot was not active, where id stops the game; otherwise, `true`.
    @discardableResult
    mutating func free(_ index: Int) -> Bool {
        guard let older = previous[index], let newer = next[index] else { return false }
        next[older] = newer
        previous[newer] = older
        next[index] = firstFree
        previous[index] = nil
        firstFree = index
        return true
    }

    /// Returns a cleared entity's slot, put at the head of the active list, freeing the oldest when none is
    /// free (`CG_AllocLocalEntity`).
    ///
    /// - Returns: The slot.
    mutating func allocate() -> Int {
        if firstFree == nil { free(oldest) }
        let index = firstFree ?? 0
        firstFree = next[index]
        entities[index] = LocalEntity()
        let head = next[Self.sentinel] ?? Self.sentinel
        next[index] = head
        previous[index] = Self.sentinel
        previous[head] = index
        next[Self.sentinel] = index
        return index
    }
}
