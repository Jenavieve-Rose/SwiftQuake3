// SPDX-License-Identifier: GPL-2.0-or-later

/// A Huffman tree that changes with each byte it codes (`huffman.c`).
///
/// Both sides start with the same tree and add each byte after coding it, so the codes never have to be sent.
/// Common bytes move towards the root and get short codes. A byte that hasn't occurred yet is sent as the code of
/// ``escape`` and then its eight bits. Nodes are also in a list ordered by weight, and id's rules for which of two
/// nodes with one weight comes first decide the codes, so they are kept exactly.
///
/// ```swift
/// var tree = HuffmanTree()
/// tree.add(UInt8(ascii: "a"))
/// tree.code(for: UInt8(ascii: "a"))  // [true]
/// ```
struct HuffmanTree {
    /// What a place in the tree stands for.
    enum Content: Equatable {
        /// A byte.
        case byte(UInt8)

        /// Every byte that hasn't occurred yet (`NYT`).
        case escape

        /// Nothing by itself: the nodes below it.
        case branch(left: Int, right: Int)
    }

    /// One place in the tree, which is one place in the list too.
    private struct Node {
        /// What the node stands for.
        var content: Content

        /// The node above, or `nil` for the root.
        var parent: Int?

        /// The next node in the list, which is at least as heavy.
        var next: Int?

        /// The node before in the list, which is at most as heavy.
        var previous: Int?

        /// How many of the bytes added are at or below the node.
        var weight: Int

        /// The index in ``blockLeaders`` for all nodes of this weight.
        var block: Int
    }

    /// The index of the node of ``Content/escape``, which is always the list's first.
    private static let escape = 0

    /// The nodes, in the order they were made.
    private var nodes = [Node(content: .escape, parent: nil, next: nil, previous: nil, weight: 0, block: 0)]

    /// The index of the node at the top.
    private(set) var root = HuffmanTree.escape

    /// The node of each byte that has occurred.
    private var leaves = [Int?](repeating: nil, count: 256)

    /// The last node in the list of each weight that occurs, or `nil` for an index that is free.
    private var blockLeaders: [Int?] = [nil]

    /// The indices of ``blockLeaders`` that are free.
    private var freeBlocks: [Int] = []

    /// Creates a tree that no byte has been added to.
    init() {}

    /// Returns what a node stands for.
    ///
    /// - Parameter node: The node's index, ``root`` or one from a ``Content/branch(left:right:)``.
    /// - Returns: The content.
    func content(of node: Int) -> Content { nodes[node].content }

    /// Returns the code of a byte, the path from the root where `true` is right (`send`).
    ///
    /// - Parameter byte: The byte, or `nil` for the code of ``Content/escape``.
    /// - Returns: The code, or `nil` when the byte hasn't occurred yet.
    /// - Complexity: O(*n*), where *n* is the code's length.
    func code(for byte: UInt8?) -> [Bool]? {
        guard var node = byte.map({ leaves[Int($0)] }) ?? Self.escape else { return nil }
        var path: [Bool] = []
        while let parent = nodes[node].parent {
            if case .branch(_, let right) = nodes[parent].content { path.append(right == node) }
            node = parent
        }
        return path.reversed()
    }

    /// Counts one more occurrence of a byte, which can change every code (`Huff_addRef`).
    ///
    /// - Parameter byte: The byte.
    mutating func add(_ byte: UInt8) {
        if let leaf = leaves[Int(byte)] {
            increment(leaf)
        } else {
            let branch = insert(byte)
            if let parent = nodes[branch].parent { increment(parent) }
        }
    }

    /// Puts a new byte in the place of the escape, which moves down beside it.
    ///
    /// - Parameter byte: A byte that hasn't occurred yet.
    /// - Returns: The index of the branch above the two.
    private mutating func insert(_ byte: UInt8) -> Int {
        let leaf = nodes.count
        let branch = leaf + 1
        let second = nodes[Self.escape].next
        let block: Int
        if let second, nodes[second].weight == 1 {
            block = nodes[second].block
        } else {
            block = makeBlock(ledBy: branch)
        }
        let parent = nodes[Self.escape].parent
        nodes.append(
            Node(
                content: .byte(byte), parent: branch, next: branch, previous: Self.escape, weight: 1, block: block))
        nodes.append(
            Node(
                content: .branch(left: Self.escape, right: leaf), parent: parent, next: second, previous: leaf,
                weight: 1, block: block))
        if let second { nodes[second].previous = branch }
        nodes[Self.escape].next = leaf
        nodes[Self.escape].parent = branch
        replaceChild(Self.escape, of: parent, with: branch)
        leaves[Int(byte)] = leaf
        return branch
    }

    /// Adds one to the weight of a node and of every node above it (`increment`).
    ///
    /// The node first changes places with the last of its weight, so that the list stays in order.
    ///
    /// - Parameter node: The node's index.
    private mutating func increment(_ node: Int) {
        let weight = nodes[node].weight
        if let next = nodes[node].next, nodes[next].weight == weight, let leader = blockLeaders[nodes[node].block] {
            if leader != nodes[node].parent { swapInTree(leader, node) }
            swapInList(leader, node)
        }
        leaveBlock(node)
        nodes[node].weight = weight + 1
        if let next = nodes[node].next, nodes[next].weight == weight + 1 {
            nodes[node].block = nodes[next].block
        } else {
            nodes[node].block = makeBlock(ledBy: node)
        }
        guard let parent = nodes[node].parent else { return }
        increment(parent)
        if let above = nodes[node].parent, nodes[node].previous == above {
            swapInList(node, above)
            if blockLeaders[nodes[node].block] == node { blockLeaders[nodes[node].block] = above }
        }
    }

    /// Takes a node out of the block of its weight, which the node before it now leads, if it is as heavy.
    ///
    /// - Parameter node: The index of the block's last node.
    private mutating func leaveBlock(_ node: Int) {
        let block = nodes[node].block
        if let previous = nodes[node].previous, nodes[previous].weight == nodes[node].weight {
            blockLeaders[block] = previous
        } else {
            blockLeaders[block] = nil
            freeBlocks.append(block)
        }
    }

    /// Returns a free index of ``blockLeaders`` after putting a node there (`get_ppnode`).
    ///
    /// - Parameter node: The node's index.
    /// - Returns: The block.
    private mutating func makeBlock(ledBy node: Int) -> Int {
        if let block = freeBlocks.popLast() {
            blockLeaders[block] = node
            return block
        }
        blockLeaders.append(node)
        return blockLeaders.count - 1
    }

    /// Changes the places of two nodes in the tree (`swap`).
    ///
    /// Two under one branch change only when `first` is on the right: id's second step undoes the first otherwise,
    /// and the codes depend on it.
    ///
    /// - Parameters:
    ///   - first: A node's index.
    ///   - second: The index of a node that is neither above nor below `first`.
    private mutating func swapInTree(_ first: Int, _ second: Int) {
        let firstParent = nodes[first].parent
        let secondParent = nodes[second].parent
        replaceChild(first, of: firstParent, with: second)
        replaceChild(second, of: secondParent, with: first)
        nodes[first].parent = secondParent
        nodes[second].parent = firstParent
    }

    /// Puts a node in the place of another under a branch, or at the top.
    ///
    /// - Parameters:
    ///   - child: The index of the node there now.
    ///   - parent: The branch's index, or `nil` for the top.
    ///   - replacement: The index of the node to put there.
    private mutating func replaceChild(_ child: Int, of parent: Int?, with replacement: Int) {
        guard let parent else {
            root = replacement
            return
        }
        guard case .branch(let left, let right) = nodes[parent].content else { return }
        nodes[parent].content =
            left == child ? .branch(left: replacement, right: right) : .branch(left: left, right: replacement)
    }

    /// Changes the places of two nodes in the list (`swaplist`).
    ///
    /// - Parameters:
    ///   - first: A node's index.
    ///   - second: The other's index. They can be neighbours.
    private mutating func swapInList(_ first: Int, _ second: Int) {
        swapLinks(first, second)
        if let next = nodes[first].next { nodes[next].previous = first }
        if let next = nodes[second].next { nodes[next].previous = second }
        if let previous = nodes[first].previous { nodes[previous].next = first }
        if let previous = nodes[second].previous { nodes[previous].next = second }
    }

    /// Exchanges what two nodes know of their neighbours, where either can be the other's.
    ///
    /// - Parameters:
    ///   - first: A node's index.
    ///   - second: The other's index.
    private mutating func swapLinks(_ first: Int, _ second: Int) {
        let (next, previous) = (nodes[first].next, nodes[first].previous)
        nodes[first].next = nodes[second].next == first ? second : nodes[second].next
        nodes[first].previous = nodes[second].previous == first ? second : nodes[second].previous
        nodes[second].next = next == second ? first : next
        nodes[second].previous = previous == second ? first : previous
    }
}
