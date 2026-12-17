// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_def.h (`aas_link_t`), botlib/be_aas_sample.c (`AAS_InitAASLinkHeap`,
// `AAS_FreeAASLinkHeap`, `AAS_AllocAASLink`, `AAS_DeAllocAASLink`, `AAS_InitAASLinkedEntities`,
// `AAS_FreeAASLinkedEntities`, `AAS_UnlinkFromAreas`)

/// The links that tie entities to the areas they touch, each link in two lists at once (`aas_link_t`,
/// `be_aas_sample.c`).
///
/// id kept a fixed heap of links, allocated once from the `max_aaslinks` variable, each with pointers to its
/// neighbours in two doubly linked lists: the areas of its entity and the entities of its area. Here the heap is an
/// array and the pointers are indexes into it (audit A14.3). A link not in use is in the free list, threaded through
/// its entity pointers as id's was, so links are given out in id's order. ``areaHeads`` holds the first link of each
/// area's list (`arealinkedentities`); an entity keeps the first link of its own list
/// (``AASEntity/firstAreaLink``).
///
/// ```swift
/// var links = AASLinkHeap()
/// links.reset(capacity: 6144)
/// let link = links.allocate()
/// ```
struct AASLinkHeap: Sendable {
    /// One link: an entity in an area.
    struct Link: Sendable {
        /// The entity's number, or -1 for the box ``AASWorld/boxAreas(mins:maxs:maximum:engine:)`` links.
        var entity: Int32 = 0

        /// The area's number.
        var area: Int32 = 0

        /// The link before this one in its area's list of entities, or in the free list.
        var previousEntity: Int?

        /// The link after this one in its area's list of entities, or in the free list.
        var nextEntity: Int?

        /// The link before this one in its entity's list of areas.
        var previousArea: Int?

        /// The link after this one in its entity's list of areas.
        var nextArea: Int?
    }

    /// The links, or `nil` before the heap is first made (`linkheap`).
    private(set) var links: [Link]?

    /// The first free link (`freelinks`).
    private var firstFree: Int?

    /// The number of free links (`numaaslinks`).
    private(set) var freeCount = 0

    /// The first link of each area's list of entities, by area number (`arealinkedentities`).
    var areaHeads: [Int?] = []

    /// Accesses a link.
    ///
    /// - Parameter index: The link's index.
    /// - Returns: The link, or an empty one when there is no heap.
    subscript(index: Int) -> Link {
        get { links?[index] ?? Link() }
        set { links?[index] = newValue }
    }

    /// Makes every link free, making the heap first if there is none (`AAS_InitAASLinkHeap`).
    ///
    /// The heap's size is decided once, by the first call; later maps reuse it. A size below 0 is 0.
    ///
    /// - Parameter capacity: The number of links when the heap is made (`max_aaslinks`).
    mutating func reset(capacity: Int) {
        let count = links?.count ?? max(0, capacity)
        links = (0..<count).map { index in
            Link(previousEntity: index > 0 ? index - 1 : nil, nextEntity: index + 1 < count ? index + 1 : nil)
        }
        firstFree = count > 0 ? 0 : nil
        freeCount = count
    }

    /// Throws the heap away (`AAS_FreeAASLinkHeap`).
    mutating func removeAll() {
        links = nil
        firstFree = nil
        freeCount = 0
    }

    /// Returns a free link taken from the free list, or `nil` when there is none (`AAS_AllocAASLink`).
    ///
    /// - Returns: The link's index.
    mutating func allocate() -> Int? {
        guard let link = firstFree else { return nil }
        firstFree = self[link].nextEntity
        if let next = firstFree { self[next].previousEntity = nil }
        freeCount -= 1
        return link
    }

    /// Puts a link back at the head of the free list (`AAS_DeAllocAASLink`).
    ///
    /// - Parameter link: The link's index.
    mutating func free(_ link: Int) {
        if let first = firstFree { self[first].previousEntity = link }
        self[link] = Link(entity: self[link].entity, area: self[link].area, nextEntity: firstFree)
        firstFree = link
        freeCount += 1
    }

    /// Takes every link of an entity's list of areas out of its area's list and frees it (`AAS_UnlinkFromAreas`).
    ///
    /// - Parameter first: The first link of the entity's list, or `nil` for none.
    mutating func unlink(from first: Int?) {
        var link = first
        while let current = link {
            let entry = self[current]
            link = entry.nextArea
            if let previous = entry.previousEntity {
                self[previous].nextEntity = entry.nextEntity
            } else {
                areaHeads[Int(entry.area)] = entry.nextEntity
            }
            if let next = entry.nextEntity { self[next].previousEntity = entry.previousEntity }
            free(current)
        }
    }
}
